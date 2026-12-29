import Foundation
import Testing
@testable import TasteTrace

struct OpenPlateTests {
    private func response(_ foods: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "choices": [["message": ["content": "{\"foods\":\(foods)}"]]]
        ])
    }

    @Test func nutritionUsesPortionWeightAndLeavesUnknownValuesBlank() throws {
        let result = try OpenPlate.decode(response("""
        [
          {"name":"scrambled eggs","estimatedGrams":80,"macrosPer100g":{"kcal":140,"carbs":1.2,"protein":10}},
          {"name":"white rice","estimatedGrams":150,"macrosPer100g":{"kcal":130,"carbs":28,"protein":2.7}},
          {"name":"broccoli","estimatedGrams":55,"macrosPer100g":null}
        ]
        """))
        #expect(result.map(\.group) == [.protein, .carbs, .vegetables])
        #expect(result.map(\.kcal) == [112, 195, nil])
        #expect(Intake(foods: result).kcal == 307)
        #expect(Intake(foods: result).incomplete)
        #expect(try OpenPlate.decode(response("[]")).isEmpty)
    }

    @Test func malformedOrUnreasonableResultsAreNotAccepted() throws {
        for row in [#"{"name":"rice","estimatedGrams":-1}"#,
                    #"{"name":" ","estimatedGrams":3}"#,
                    #"{"name":"rice","estimatedGrams":50,"macrosPer100g":{"kcal":999999}}"#] {
            let body = try response("[\(row)]")
            #expect(throws: OpenPlate.Failure.self) { try OpenPlate.decode(body) }
        }
        #expect(throws: OpenPlate.Failure.self) { try OpenPlate.decode(Data()) }
    }

    @Test func sendsOneResizedPhotoAndOnlyUsesTrustedTransports() throws {
        for address in ["http://example.org", "https://user:pass@example.org", "https://example.org/?k=token", ""] {
            #expect(throws: OpenPlate.Failure.self) { try OpenPlate(address: address, key: "test") }
        }
        #expect(throws: OpenPlate.Failure.self) { try OpenPlate(address: "https://example.org", key: " ") }
        let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let store = LocalJournal(folder: dir)
        try store.prepare()
        defer { try? FileManager.default.removeItem(at: dir) }
        let meal = try store.saveImport(FoodPhoto.sample(2759, at: .now), after: Data("after image".utf8))
        let original = try Data(contentsOf: meal.url)
        let api = try OpenPlate(address: "http://127.0.0.1:8300/v1/", key: "test")
        let request = try api.request(for: meal)
        #expect(request.url?.absoluteString == "http://127.0.0.1:8300/v1/chat/completions")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test")
        #expect(request.httpMethod == "POST")
        let data = try #require(request.httpBody)
        let payload = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(payload["model"] as? String == "openplate-plate-1")
        let messages = try #require(payload["messages"] as? [[String: Any]])
        let parts = try #require(messages.first?["content"] as? [[String: Any]])
        let urls = parts.compactMap { ($0["image_url"] as? [String: String])?["url"] }
        #expect(urls.count == 1)
        let encoded = try #require(urls.first?.split(separator: ",").last)
        let bytes = try #require(Data(base64Encoded: String(encoded)))
        let image = try FoodPhoto.decode(bytes)
        #expect(max(image.width, image.height) <= 1280)
        #expect(FoodPhoto.photoDate(bytes) == nil)
        #expect(try Data(contentsOf: meal.url) == original)
        #expect(try store.readFoods(for: meal).isEmpty)
    }
}
