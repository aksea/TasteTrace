import SwiftUI

/// OpenPlate Inference's plate-scanning API. The endpoint and token live only for this app session.
struct OpenPlate: MealAnalyzing {
    let baseURL: URL
    private let key: String

    enum Failure: LocalizedError {
        case address, key, denied, connection, malformed, busy
        var errorDescription: String? {
            switch self {
            case .address: tr("请填写 HTTPS 服务地址或本机回环地址。", "Enter an HTTPS server or a loopback address.")
            case .key: tr("请输入实例的访问令牌。", "Enter the instance access token.")
            case .denied: tr("访问令牌无效。", "The access token was rejected.")
            case .connection: tr("无法连接 OpenPlate，请检查服务地址。", "Can’t reach OpenPlate. Check the server address.")
            case .malformed: tr("无法读取识别结果。", "Couldn’t read the OpenPlate result.")
            case .busy: tr("识别服务繁忙，请稍后再试。", "The service is busy. Try again later.")
            }
        }
    }

    init(address: String, key: String) throws {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var url = URL(string: address, encodingInvalidCharacters: false),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
              url.fragment == nil, url.query == nil,
              url.scheme == "https" || (url.scheme == "http" && ["127.0.0.1", "localhost", "[::1]"].contains(host))
        else { throw Failure.address }
        if url.lastPathComponent != "v1" { url.append(path: "v1") }
        let token = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, token.utf8.allSatisfy({ (33...126).contains($0) }) else { throw Failure.key }
        self.baseURL = url
        self.key = token
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    func request(for meal: Meal) throws -> URLRequest {
        // Only the pre-meal frame. Re-encoding also drops EXIF, GPS and camera-specific trailers.
        let image = try FoodPhoto.decode(Data(contentsOf: meal.url), limit: 1280)
        let jpeg = try FoodPhoto.jpeg(image)
        let content: [[String: Any]] = [
            ["type": "text", "text": "Identify the foods and estimate each portion in grams."],
            ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + jpeg.base64EncodedString()]]
        ]
        var request = URLRequest(url: baseURL.appending(path: "chat/completions"), timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": "openplate-plate-1", "messages": [["role": "user", "content": content]]
        ])
        return request
    }

    func foods(for meal: Meal) async throws -> [Food] {
        try Task.checkCancellation()
        let request = try request(for: meal)
        try Task.checkCancellation()
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        do {
            let (data, response) = try await session.data(for: request, delegate: NoRedirect())
            try Task.checkCancellation()
            switch (response as? HTTPURLResponse)?.statusCode {
            case 200: return try Self.decode(data)
            case 401, 403: throw Failure.denied
            case 429, 503: throw Failure.busy
            default: throw Failure.connection
            }
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw Failure.connection
        }
    }

    private struct Completion: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable { let content: String }
            let message: Message
        }
        let choices: [Choice]
    }

    private struct Plate: Decodable {
        struct Macros: Decodable { let kcal, protein, carbs: Double? }
        struct Portion: Decodable {
            let name: String
            let estimatedGrams: Double
            let macrosPer100g: Macros?
        }
        let foods: [Portion]
    }

    static func decode(_ data: Data) throws -> [Food] {
        let decoder = JSONDecoder()
        guard data.count <= 1_048_576,
              let content = try? decoder.decode(Completion.self, from: data).choices.first?.message.content,
              let plate = try? decoder.decode(Plate.self, from: Data(content.utf8)),
              plate.foods.count <= 50 else { throw Failure.malformed }
        return try plate.foods.map { item in
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let grams = item.estimatedGrams
            guard (1...150).contains(name.count), (1...9999).contains(grams) else { throw Failure.malformed }
            let energy = try item.macrosPer100g?.kcal.map { rate -> Int in
                guard (0...1000).contains(rate) else { throw Failure.malformed }
                return Int((grams * rate / 100).rounded())
            }
            // OpenPlate reports nutrient amounts, not the three food groups used by this journal.
            let lower = name.lowercased()
            let vegetables = ["broccoli", "lettuce", "vegetable", "salad", "cabbage", "tomato", "carrot",
                              "spinach", "greens", "mushroom", "cucumber", "bok choy", "celery", "cauliflower"]
            let protein = (item.macrosPer100g?.protein ?? 0) > (item.macrosPer100g?.carbs ?? 0)
            let group: FoodGroup = vegetables.contains(where: lower.contains) ? .vegetables : protein ? .protein : .carbs
            return Food(name: name, group: group, grams: Int(grams.rounded()), kcal: energy)
        }
    }
}

struct AnalysisServicePanel: View {
    let model: JournalModel
    @Environment(\.dismiss) private var dismiss
    @ViewState private var address = ""
    @ViewState private var token = ""
    @ViewState private var problem: String?

    var body: some View {
        VStack(spacing: 16) {
            PanelHeading(title: tr("热量识别", "Calorie analysis"))
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Label("OpenPlate Inference", systemImage: "fork.knife").tasteFont(20, .bold)
                    Text(tr("这项开源服务从餐图估算食物和份量，默认使用 USDA FoodData Central 的营养数据计算热量。",
                            "This open-source service estimates foods and portions from a photo. Its default nutrition source is USDA FoodData Central."))
                        .tasteFont(15).fixedSize(horizontal: false, vertical: true)
                    if let service = model.analyzer as? OpenPlate {
                        Text(service.baseURL.absoluteString).tasteFont(14).textSelection(.enabled)
                        Button(tr("断开服务", "Disconnect"), role: .destructive) {
                            model.analyzer = nil
                            dismiss()
                        }.frame(minHeight: 44)
                    } else {
                        Text(tr("连接自托管实例", "Use a self-hosted instance")).tasteFont(16, .semibold).padding(.top, 10)
                        TextField(tr("服务地址", "Server URL"), text: $address)
                            #if os(iOS)
                            .textInputAutocapitalization(.never).keyboardType(.URL).textContentType(.URL)
                            #endif
                            .autocorrectionDisabled()
                            .padding(14).card(12, shadow: false)
                        SecureField(tr("访问令牌", "Access token"), text: $token)
                            #if os(iOS)
                            .textContentType(.oneTimeCode)
                            #endif
                            .privacySensitive()
                            .padding(14).card(12, shadow: false)
                        if let problem { Text(problem).tasteFont(14).foregroundStyle(.red) }
                        Button(tr("仅本次使用", "Use for this session")) {
                            do {
                                model.analyzer = try OpenPlate(address: address, key: token)
                                token = ""
                                dismiss()
                            } catch { problem = error.localizedDescription }
                        }.buttonStyle(FilledAction())
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(20).journalStyle()
        #if os(macOS)
        .frame(width: 380, height: 510)
        #endif
    }
}
