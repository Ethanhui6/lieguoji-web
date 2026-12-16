@main enum FrameDemand698Probe {
    static func main() {
        for state in 0..<32 {
            let deferToTick = MapFrameDemand.coalesceUpdate(hasTick: state & 1 != 0,
                playing: state & 2 != 0, covered: state & 4 != 0,
                cameraActive: state & 8 != 0, metalLabels: state & 16 != 0)
            precondition(deferToTick == (state == 19))
        }
        print("PASS 32 combinations, only active visible Metal cruise merges updates")
    }
}
