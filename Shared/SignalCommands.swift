import BetterBlueKit
import Foundation

/// Flash lights / horn and lights, and Find My Car. BetterBlueKit doesn't wrap these, so this
/// sends the same requests the MyHyundai app does (endpoints and headers
/// match hyundai_kia_connect_api's HyundaiBlueLinkApiUSA).
enum SignalKind: String, Sendable {
    case lights, hornAndLights

    var path: String { self == .lights ? "ac/v2/rcs/rhl/light" : "ac/v2/rcs/rhl/hnl" }
}

enum SignalCommands {
    static let host = "api.telematics.hyundaiusa.com"

    static func send(_ kind: SignalKind, vehicle: Vehicle, token: AuthToken, credentials: Credentials) async throws {
        guard let url = URL(string: "https://\(host)/\(kind.path)") else { return }
        var request = request(url, method: "POST", vehicle: vehicle, token: token, credentials: credentials)
        request.httpBody = try JSONSerialization.data(withJSONObject: ["userName": credentials.username, "vin": vehicle.vin])
        _ = try await perform(request)
    }

    /// Asks the car for its current GPS fix (`rcs/rfc/findMyCar`). Slower than
    /// the cached status and rate-limited by Hyundai, so only on request.
    static func findMyCar(vehicle: Vehicle, token: AuthToken, credentials: Credentials) async throws -> VehicleStatus.Location {
        guard let url = URL(string: "https://\(host)/ac/v2/rcs/rfc/findMyCar") else {
            throw APIError(message: "Bad URL", apiName: "Ion")
        }
        let json = try await perform(request(url, method: "GET", vehicle: vehicle, token: token, credentials: credentials))
        func number(_ value: Any?) -> Double? { (value as? Double) ?? (value as? String).flatMap(Double.init) }
        guard let coord = json["coord"] as? [String: Any],
              let lat = number(coord["lat"]), let lon = number(coord["lon"]) else {
            throw APIError(message: "The car didn't report a location", apiName: "Ion")
        }
        return VehicleStatus.Location(latitude: lat, longitude: lon)
    }

    /// Headers match hyundai_kia_connect_api's `_get_vehicle_headers`.
    private static func request(_ url: URL, method: String, vehicle: Vehicle, token: AuthToken,
                                credentials: Credentials) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMddHHmmss"
        let headers: [String: String] = [
            "client_id": "m66129Bb-em93-SPAHYN-bZ91-am4540zp19920",
            "clientSecret": "v558o935-6nne-423i-baa8",
            "User-Agent": "okhttp/3.12.0",
            "Content-Type": "application/json",
            "Accept": "application/json, text/plain, */*",
            "accessToken": token.accessToken,
            "language": "0", "to": "ISS", "from": "SPA", "encryptFlag": "false",
            "offset": "-5", "brandIndicator": "H",
            "origin": "https://\(host)", "referer": "https://\(host)/login",
            "username": credentials.username,
            "blueLinkServicePin": credentials.pin,
            "refresh": "false",
            "gen": String(vehicle.generation),
            "registrationId": vehicle.regId,
            "vin": vehicle.vin,
            "APPCLOUD-VIN": vehicle.vin,
            "payloadGenerated": formatter.string(from: Date()),
            "includeNonConnectedVehicles": "Y",
        ]
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        return request
    }

    private static func perform(_ request: URLRequest) async throws -> [String: Any] {
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        if json["errorSubCode"] as? String == "HT_534" {
            throw APIError(message: "Hyundai's request limit was reached. Try again later.", code: status, apiName: "Ion")
        }
        if let message = json["errorMessage"] as? String {
            throw APIError(message: message, code: status, apiName: "Ion")
        }
        guard (200...299).contains(status) else {
            if status == 401 { throw APIError.invalidCredentials("Session expired", apiName: "Ion") }
            throw APIError(message: "Bluelink returned HTTP \(status)", code: status, apiName: "Ion")
        }
        return json
    }
}
