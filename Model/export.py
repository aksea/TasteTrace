"""Build the local, offline TasteTrace Core ML resources on a Mac with Xcode."""
import argparse
import hashlib
from pathlib import Path
import shutil
import subprocess
import tempfile

import coremltools as ct
import numpy as np
import torch
from torch import nn
from torch.nn.functional import linear

from encoder import Encoder, MODEL_NAME

HERE = Path(__file__).resolve().parent
OUT = HERE.parent / "App/Models"
ENCODER_SHA = "3e1a3ea6b3c5847053e86f8896a331b24478cdd7207e3661ccddea73986a124e"


class MealHead(nn.Module):
    def __init__(self, ck):
        super().__init__()
        if (ck["mode"], ck["hz"], ck["window"], ck["steps"], ck["gyro"], ck["acceleration"]) != (
                "gru", 50, 256, 4, "zeros", "m/s^2"):
            raise ValueError("Unexpected detector configuration")
        if ck["encoder"] != MODEL_NAME or ck["mu"].shape != (256,) or ck["std"].shape != (256,):
            raise ValueError("The GRU and normalization must match teacher59")
        self.gru = nn.GRU(256, 64, batch_first=True)
        self.head = nn.Linear(64, 1)
        self.load_state_dict(ck["state"], strict=True)
        self.register_buffer("mu", ck["mu"])
        self.register_buffer("std", ck["std"])
        self.clip = ck["clip"]

    def forward(self, features):
        x = ((features - self.mu) / self.std).clamp(-self.clip, self.clip)
        # Fixed four-step unroll. PyTorch applies reset *after* the recurrent affine.
        h = torch.zeros(1, 64)
        for i in range(4):
            ir, iz, inn = linear(x[:, i], self.gru.weight_ih_l0, self.gru.bias_ih_l0).chunk(3, -1)
            hr, hz, hn = linear(h, self.gru.weight_hh_l0, self.gru.bias_hh_l0).chunk(3, -1)
            z = (iz + hz).sigmoid()
            n = (inn + (ir + hr).sigmoid() * hn).tanh()
            h = n + z * (h - n)
        return self.head(h).sigmoid()


def convert(directory, name, module, example, input_name, output_name):
    traced = torch.jit.trace(module, example, check_trace=False)
    model = ct.convert(traced, inputs=[ct.TensorType(name=input_name, shape=example.shape)],
                       outputs=[ct.TensorType(name=output_name)],
                       minimum_deployment_target=ct.target.iOS17,
                       compute_precision=ct.precision.FLOAT32, compute_units=ct.ComputeUnit.CPU_ONLY)
    predicted = model.predict({input_name: example.numpy()})[output_name]
    np.testing.assert_allclose(predicted, module(example).numpy(), atol=0.0005, rtol=0.0005)
    package = directory / (name + ".mlpackage")
    model.save(str(package))
    subprocess.run(["xcrun", "coremlcompiler", "compile", package, directory], check=True)


@torch.no_grad()
def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("weights", type=Path, help="teacher59 encoder.pt")
    weights = parser.parse_args().weights
    with weights.open("rb") as f:
        if hashlib.file_digest(f, "sha256").hexdigest() != ENCODER_SHA:
            raise ValueError("Expected the compact teacher59 encoder.pt")
    torch.set_num_threads(4)
    encoder = Encoder(torch.load(weights, weights_only=True, map_location="cpu")).eval()
    detector = MealHead(torch.load(HERE / "gru.pt", weights_only=True, map_location="cpu")).eval()
    torch.manual_seed(42)
    xyz = torch.randn(1, 256, 3) + torch.tensor([0., 0., 9.8])
    features = torch.cat([encoder(xyz.roll(i, 1)) for i in range(4)]).unsqueeze(0)
    x = ((features - detector.mu) / detector.std).clamp(-detector.clip, detector.clip)
    expected = detector.head(detector.gru(x)[1][-1]).sigmoid()
    torch.testing.assert_close(detector(features), expected)
    with tempfile.TemporaryDirectory() as tmp:
        directory = Path(tmp)
        convert(directory, "MealHead59", detector, features, "features", "score")
        convert(directory, "RingEncoder59", encoder, xyz, "xyz", "embedding")
        OUT.mkdir(exist_ok=True)
        for name in ("MealHead59.mlmodelc", "RingEncoder59.mlmodelc"):
            if (OUT / name).exists():
                shutil.rmtree(OUT / name)
            shutil.copytree(directory / name, OUT / name)
        # Drop generated files from earlier deployments.
        for legacy in ("MealHead.mlmodelc", "RingEncoder.mlmodelc", "MealHead63.mlmodelc", "RingEncoder63.mlmodelc"):
            if (OUT / legacy).is_dir():
                shutil.rmtree(OUT / legacy)
    print("Verified and compiled both models into", OUT)


if __name__ == "__main__":
    main()
