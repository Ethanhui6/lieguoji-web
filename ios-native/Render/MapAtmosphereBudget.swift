public enum MapAtmosphereBudget: Sendable {
    public static func mode(
        season: Float,
        thermal: Int,
        hasLocalWeather: Bool,
        enabled: Bool
    ) -> Float {
        guard enabled, season.isFinite else { return 0 }
        guard season == 1 || season == 2 || season == 4 || season == 5 else { return 0 }
        switch thermal {
        case 0:
            if season == 5 {
                return hasLocalWeather ? 5 : 0
            }
            return season
        case 1:
            return hasLocalWeather ? 5 : 0
        default:
            return 0
        }
    }
}

public struct PresentationSlices: Sendable {
    public private(set) var movingMs: [Double] = []
    public private(set) var stillMs: [Double] = []
    public private(set) var transitionMs: [Double] = []
    public private(set) var interruptedMs: [Double] = []

    private var lastTime: Double?
    private var lastMoving = false
    private var lastSegment = 0

    public init() {}

    public mutating func record(time: Double, moving: Bool, segment: Int) {
        guard time.isFinite, time > 0 else { return }
        guard let previousTime = lastTime else {
            lastTime = time
            lastMoving = moving
            lastSegment = segment
            return
        }
        guard time > previousTime else { return }
        let deltaMs = (time - previousTime) * 1000
        guard deltaMs.isFinite, deltaMs > 0 else { return }
        if segment != lastSegment {
            interruptedMs.append(deltaMs)
        } else if moving != lastMoving {
            transitionMs.append(deltaMs)
        } else if moving {
            movingMs.append(deltaMs)
        } else {
            stillMs.append(deltaMs)
        }
        lastTime = time
        lastMoving = moving
        lastSegment = segment
    }
}
