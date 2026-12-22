// Calls the system's private Apple TransitionPlanner (SonicKit/MusicKit) to turn two Apple Music
// analysis JSONs into a transition JSON. The shadow module in tweak/Support only declares the
// system Swift API; everything runs from Apple's framework on the phone.
import Foundation
import Darwin
import _SonicKit_MusicKit_Packages

private func fail(_ errorOut: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?, _ message: String) -> UnsafeMutablePointer<CChar>? {
    if let errorOut { errorOut.pointee = strdup(message) }
    return nil
}

private func musicKitDuration(_ data: Data) -> Double? {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let musicKit = root["musicKit"] as? [String: Any],
          let payload = musicKit["_0"] as? [String: Any] else { return nil }
    return (payload["duration"] as? NSNumber)?.doubleValue
}

@_cdecl("SGAppleAutoMixPlan")
public func SGAppleAutoMixPlan(_ fromJSON: UnsafePointer<CChar>?, _ toJSON: UnsafePointer<CChar>?,
                               _ errorOut: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> UnsafeMutablePointer<CChar>? {
    guard let fromJSON, let toJSON else { return fail(errorOut, "missing analysis JSON") }
    let fromData = Data(String(cString: fromJSON).utf8)
    let toData = Data(String(cString: toJSON).utf8)
    let decoder = JSONDecoder()
    let fromAnalysis: TransitionPlanner.Song.Analysis
    let toAnalysis: TransitionPlanner.Song.Analysis
    do {
        fromAnalysis = try decoder.decode(TransitionPlanner.Song.Analysis.self, from: fromData)
    } catch {
        return fail(errorOut, "from analysis: \(error)")
    }
    do {
        toAnalysis = try decoder.decode(TransitionPlanner.Song.Analysis.self, from: toData)
    } catch {
        return fail(errorOut, "to analysis: \(error)")
    }
    do {
        let fromSong = try TransitionPlanner.Song(id: .init("from"), duration: musicKitDuration(fromData), analysis: fromAnalysis, context: nil)
        let toSong = try TransitionPlanner.Song(id: .init("to"), duration: musicKitDuration(toData), analysis: toAnalysis, context: nil)
        let planner = try TransitionPlanner(configuration: .default)
        let result = try planner.transition(from: fromSong, to: toSong, criteria: .default)
        switch result {
        case .success(let transition):
            let data = try JSONEncoder().encode(transition)
            guard let string = String(data: data, encoding: .utf8) else { return fail(errorOut, "transition JSON is not UTF-8") }
            return strdup(string)
        case .failure(let reason):
            return fail(errorOut, "planner returned a failure: \(reason)")
        }
    } catch {
        return fail(errorOut, "planner: \(error)")
    }
}
