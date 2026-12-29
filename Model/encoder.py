"""Fixed-shape inference for the TasteTrace teacher59 patch-8 encoder.

Trace the shared layers with explicit low-rank adapters. This avoids tracing
torch.func.functional_call or materializing 14 copies of the shared weights.
"""
import math

import torch
from torch import nn
from torch.nn import functional as F

MODEL_NAME = "imuformer_causal_share_base_patch8"
TEACHER_SHA = "39bd87c930af13c1032d0116c3b35485ca46d424cd654a8ff7acc904fb7bb06e"
ROUTE = [0] + [1] * 14 + [2]


class Encoder(nn.Module):
    def __init__(self, checkpoint):
        super().__init__()
        if checkpoint["model"] != MODEL_NAME or checkpoint["sha"] != TEACHER_SHA:
            raise ValueError("Expected the teacher59 patch-8 inference checkpoint")
        for name, tensor in checkpoint["state"].items():
            self.register_buffer(name.replace(".", "_"), tensor)
        # 32 patches + final CLS, patch size 8, 100 Hz RoPE reference, 50 Hz ring.
        inverse = torch.exp(torch.arange(0, 32, 2) * (-math.log(100.0) / 32))
        angles = torch.arange(33)[:, None] * 16.0 * inverse.repeat_interleave(2)
        self.register_buffer("sine", angles.sin())
        self.register_buffer("cosine", angles.cos())
        self.register_buffer("causal", torch.full((33, 33), -1e9).triu(1))

    def weight(self, key):
        return getattr(self, key.replace(".", "_"))

    def norm(self, x, key, width=256):
        return F.layer_norm(x, (width,), self.weight(key + ".weight"), self.weight(key + ".bias"), 1e-6)

    def project(self, x, layer, bank, name, index):
        prefix = f"transformer.{bank}"
        key = f"{prefix}.bank.{ROUTE[layer]}.{name}"
        parts = [F.linear(part, self.weight(f"{key}.linears.{i}.weight"))
                 for i, part in enumerate(x.chunk(2, dim=-1))]
        y = torch.cat(parts, dim=-1)
        if name in ("proj", "fc1", "fc2"):
            y = y + self.weight(key + ".bias")
        if ROUTE[layer] == 1:
            adapter = f"{prefix}.adapters.{layer}.{index}"
            diag = self.weight(adapter + ".diag")
            if name == "fc1":
                direct = (x.unsqueeze(-2) * diag.reshape(3, 256)).flatten(-2)
            elif name == "fc2":
                direct = (x * diag).reshape(1, 33, 3, 256).sum(-2)
            else:
                direct = x * diag
            low = F.linear(x, self.weight(adapter + ".low_rank_a.weight"))
            y = y + (direct + F.linear(low, self.weight(adapter + ".low_rank_b.weight")))
        return y

    def rotate(self, x):
        pairs = torch.stack((-x[..., 1::2], x[..., ::2]), dim=-1).flatten(-2)
        return x * self.cosine + pairs * self.sine

    def forward(self, xyz):
        imu = torch.cat((xyz, torch.zeros_like(xyz)), dim=-1)
        patches = F.conv1d(imu.transpose(1, 2), self.patchify_weight, self.patchify_bias, stride=8)
        x = torch.cat((patches.transpose(1, 2), self.cls_token), dim=1)
        for layer, group in enumerate(ROUTE):
            z = self.norm(x, f"transformer.norm1.bank.{layer}")
            q, k, v = [self.project(z, layer, "attn", name, i).reshape(1, 33, 8, 32).transpose(1, 2)
                       for i, name in enumerate(("q_proj", "k_proj", "v_proj"))]
            q = self.rotate(self.norm(q, f"transformer.attn.bank.{group}.q_norm", 32))
            k = self.rotate(self.norm(k, f"transformer.attn.bank.{group}.k_norm", 32))
            weights = (q @ k.transpose(-2, -1)) * (32 ** -0.5) + self.causal
            context = (weights.softmax(-1) @ v).transpose(1, 2).reshape(1, 33, 256)
            x = x + self.project(context, layer, "attn", "proj", 3)
            z = self.norm(x, f"transformer.norm2.bank.{layer}")
            hidden = F.gelu(self.project(z, layer, "mlp", "fc1", 0))
            x = x + self.project(hidden, layer, "mlp", "fc2", 1)
        return self.norm(x[:, -1, :], "final_norm")
