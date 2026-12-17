struct ZoomRenderBudget: Sendable {
    private static let staleWindow = 0.5
    private static let highFrameSeconds = 0.0167
    private static let spikeFrameSeconds = 0.028
    private static let coolFrameSeconds = 0.011
    private static let highFramesToEnter = 2
    private static let coolFramesToExit = 4
    private static let enterScale = 10.0
    private static let exitScale = 8.0

    private var lastSampleTime: Double?
    private var gpuPressured = false
    private var highStreak = 0
    private var coolStreak = 0
    private var lightGrainActive = false

    init() {}

    mutating func record(gpuSeconds: Double, at now: Double) {
        guard gpuSeconds.isFinite, gpuSeconds > 0, now.isFinite, now >= 0 else { return }
        if let last = lastSampleTime, now < last || now - last >= Self.staleWindow {
            resetPressure()
        }
        lastSampleTime = now

        if gpuPressured {
            coolStreak = gpuSeconds < Self.coolFrameSeconds ? coolStreak + 1 : 0
            if coolStreak >= Self.coolFramesToExit { resetPressure() }
        } else if gpuSeconds > Self.spikeFrameSeconds {
            gpuPressured = true
            highStreak = 0
        } else if gpuSeconds > Self.highFrameSeconds {
            highStreak += 1
            if highStreak >= Self.highFramesToEnter {
                gpuPressured = true
                highStreak = 0
            }
        } else {
            highStreak = 0
        }
    }

    mutating func useLightGrain(scale: Double, moving: Bool, at now: Double) -> Bool {
        guard now.isFinite, now >= 0 else {
            lightGrainActive = false
            return false
        }
        if let last = lastSampleTime, now < last || now - last >= Self.staleWindow {
            resetPressure()
            lastSampleTime = nil
        }
        guard moving, scale.isFinite, scale > 0, gpuPressured, lastSampleTime != nil else {
            lightGrainActive = false
            return false
        }
        lightGrainActive = scale > (lightGrainActive ? Self.exitScale : Self.enterScale)
        return lightGrainActive
    }

    private mutating func resetPressure() {
        gpuPressured = false
        highStreak = 0
        coolStreak = 0
        lightGrainActive = false
    }
}
