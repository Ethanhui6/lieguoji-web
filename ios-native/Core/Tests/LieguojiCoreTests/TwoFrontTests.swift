import XCTest
@testable import LieguojiCore

final class TwoFrontTests: XCTestCase {
    private typealias F = ArmyOrders.CouncilForceSnap
    private func force(_ id:String, _ troops:Double = 2000, at p:Int = 1, toward:Int? = nil,
                      manual:Bool = false, retreat:Bool = false, regroup:Bool = false, engaged:Bool = false) -> F {
        F(id:id,nation:"ours",troops:troops,x:Double(p)*10,y:0,cell:p,provinceIndex:p,provinceController:"ours",
          manual:manual,retreating:retreat,reorganizing:regroup,fighting:engaged,still:toward == nil || toward == p,
          pledge:nil,ordered:toward,waited:0,morale:90,supplies:90,troopRatio:1.0,resting:false,isFast:false)
    }
    // W - depot - E with one enemy behind each front. Geometry, access and IQ fixed.
    private func context(_ troops:[F],_ w:Double,_ e:Double,_ day:Int,capital:Int = 1,siege:Double = 0) -> ArmyOrders.CouncilContext {
        let p = ["west","depot","east","red","blue"]
        let owner = ["ours","ours","ours","red","blue"]
        let ix = Dictionary(uniqueKeysWithValues:p.enumerated().map{($0.element,$0.offset)})
        let geo = ArmyOrders.Geography(cellFeature:[0,0,0,0,0],coasts:[],provinceFeature:Dictionary(uniqueKeysWithValues:p.map{($0,0)}))
        let total = troops.reduce(0.0){$0+$1.troops}
        var present:[[String:Double]] = [["red":w],[:],["blue":e],[:],[:]]
        for f in troops where !f.retreating { present[f.provinceIndex!]["ours",default:0] += f.troops }
        let sieges:[ArmyOrders.CouncilSiegeSnap] = siege == 0 ? [] : [.init(provinceId:p[2],controller:"ours",prog:siege)]
        return ArmyOrders.CouncilContext(provIds:p,provControllers:owner,provLegalOwners:owner.map{Optional($0)},contestedByOwner:[:],
            provCenters:[(0,0),(10,0),(20,0),(-10,0),(30,0)],provNeighbors:[[1,3],[0,2],[1,4],[0],[2]],
            protrudingFlags:Array(repeating:false,count:5),provDefense:Array(repeating:1,count:5),provMountain:Array(repeating:false,count:5),
            provinceAt:ix,ownedBy:["ours":[0,1,2],"red":[3],"blue":[4]],presentTroopsByProv:present,geo:geo,
            forcesOf:["ours":troops],strength:["ours":total,"red":w,"blue":e],people:["ours":50000,"red":50000,"blue":50000],
            meanPopulation:50000,sieges:sieges,capitalByNation:["ours":capital],iqByNation:[:],retreatFloorByNation:[:],nationIndex:["ours":0,"red":1,"blue":2],
            accessBits:[1,2,4],wordStride:1,nationCount:3,ports:[],portPidSet:[],seed:"B03.1",blunderDayBucket:day/10,
            worldDay:day,scenarioId:"",isHistoricalRoute:false,specByNation:[:],firedEvents:[],unitKindsEnabled:true,
            strategicMustHold:[],theaterBreach:[:],theaterPinches:[:],theaterSuperForts:[:])
    }

    private func jobs(_ units: [F], west: Double = 1200, east: Double = 1000, day: Int = 0,
                      capital: Int = 1, siege: Double = 0) -> [String: WarCouncil.Duty] {
        let c = context(units, west, east, day, capital: capital, siege: siege)
        return ArmyOrders.warPlanPure(nation: "ours", enemies: ["red", "blue"], c)
    }

    func testTinyDailyChangesPreserveMarchingDirection() {
        for cadence in [1, 3] {
            for first in [0, 2] {
                var post = first
                for day in stride(from: 0, to: 30, by: cadence) {
                    let delta = day.isMultiple(of: 2) ? 1.0 : -1.0
                    let plan = jobs([force("R", toward: post)], west: 1000 + delta, east: 1000 - delta, day: day)
                    XCTAssertEqual(plan["R"], .defend(first))
                    post = plan["R"]?.province ?? -1
                }
            }
        }
    }

    func testCapitalUrgentSiegeThreatEndedAndMajorSwingOverride() {
        let one = [force("R", toward: 0)]
        XCTAssertEqual(jobs(one, east: 500, capital: 2)["R"], .defend(2))
        XCTAssertEqual(jobs(one, east: 950, siege: 0.73)["R"], .defend(2))
        XCTAssertEqual(jobs(one, west: 0)["R"], .defend(2))
        XCTAssertEqual(jobs(one, east: 1800)["R"], .defend(2))
    }

    func testEngagedForceCountsAtContactRegardlessOfOldTarget() {
        for target: Int? in [nil, 0, 2] {
            let plan = jobs([force("Z", 1700, at: 0, toward: target, engaged: true), force("A")])
            XCTAssertEqual(plan["Z"], .defend(0))
            XCTAssertEqual(plan["A"], .defend(2))
        }
    }

    func testLeaveEastColumnIntactAndSendFreeReserveWest() {
        let plan = jobs([force("W", 800, toward: 0), force("E", 1500, toward: 2), force("R", 800)])
        XCTAssertEqual(plan, ["W": .defend(0), "E": .defend(2), "R": .defend(0)])
    }

    func testNoAvailableArmyMeansNoPromise() {
        let unavailable = [force("A", manual: true), force("B", retreat: true), force("C", regroup: true)]
        XCTAssertTrue(jobs(unavailable, capital: 2).isEmpty)
    }

    func testLandingOnlyProtectsLastDryLinkAfterRealCrossing() {
        var route = ArmyTravel(origin: .init(x: 0, y: 0), nodes: [1, 2, 3, 4])
        func finish(_ cell: Int, _ dest: Int = 4, water: [Int] = [1, 2]) -> Bool {
            MarchProgress.finishingLanding(route, at: cell, post: dest, isSea: water.contains)
        }
        route.leg = 1
        XCTAssertFalse(finish(2))
        route.crossed = true
        XCTAssertTrue(finish(3))
        XCTAssertFalse(finish(3, 1))
        XCTAssertFalse(finish(3, water: []))
        XCTAssertFalse(finish(3, water: [1, 2, 4]))
        route.leg = 2
        route.crossed = false
        XCTAssertTrue(finish(3))
        XCTAssertFalse(finish(4))
        route.status = .blocked
        XCTAssertFalse(finish(3))
        route.status = .arrived
        XCTAssertFalse(finish(4))
    }

    func testPostRequiresLiveJourneyOrRealPresence() {
        var tr = ArmyTravel(origin: .init(x: 0, y: 0), nodes: [10, 11, 12])
        func posted(_ target: Int, at province: Int) -> Int? {
            WarCouncil.activePost(target, travel: tr, province: province, targetCell: { $0 + 10 })
        }
        XCTAssertEqual(posted(2, at: 0), 2)
        XCTAssertNil(posted(1, at: 0))
        tr.status = .blocked
        XCTAssertNil(posted(2, at: 0))
        tr.status = .halted
        XCTAssertNil(posted(2, at: 0))
        tr.status = .arrived
        XCTAssertEqual(posted(2, at: 2), 2)
    }
}
