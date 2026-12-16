struct ContactPressure: Equatable {
    private(set) var encircledCount: Int
    private(set) var cutSupplyCount: Int

    init(encircledCount: Int = 0, cutSupplyCount: Int = 0) {
        self.encircledCount = max(0, encircledCount)
        self.cutSupplyCount = max(0, cutSupplyCount)
    }

    mutating func add(encircled: Bool, cutSupply: Bool) {
        if encircled { encircledCount += 1 }
        if cutSupply { cutSupplyCount += 1 }
    }

    var title: String? {
        switch (encircledCount > 0, cutSupplyCount > 0) {
        case (true, true): return "受围 · 断粮"
        case (true, false): return "受围"
        case (false, true): return "断粮"
        case (false, false): return nil
        }
    }

    var summary: String? {
        Self.summary(encircled: encircledCount, cutSupply: cutSupplyCount)
    }

    static func summary(encircled: Int, cutSupply: Int) -> String? {
        switch (encircled > 0, cutSupply > 0) {
        case (true, true): return "受围 \(encircled) 支 · 断粮 \(cutSupply) 支"
        case (true, false): return "受围 \(encircled) 支"
        case (false, true): return "断粮 \(cutSupply) 支"
        case (false, false): return nil
        }
    }
}
