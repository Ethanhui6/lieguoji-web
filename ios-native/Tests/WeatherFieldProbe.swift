import Foundation

@main enum WeatherFieldProbe {
    static func main() {
        typealias Z = WeatherField.Zone
        let input: [Z] = (0..<20).map { i in
            let x = 45 + 78 * Float(i)
            return (x, 250, 32, Float(1 + i % 5))
        }
        func field(_ list: [Z]) -> WeatherField? {
            WeatherField(width: 1600, height: 900, zones: list)
        }
        func sample(_ f: WeatherField, x: Float, y: Float) -> [Int] {
            let i = (Int(y / 900 * Float(f.rows)) * f.columns + Int(x / 1600 * Float(f.columns))) * 4
            return Array(f.rgba[i..<(i + 4)]).map(Int.init)
        }
        precondition(field([]) == nil)
        precondition(field([(.nan,0,22,1),(10,10,0,1),(5,2,20,6),(0,2,5,.nan)]) == nil)
        let scene = field(input)!
        precondition(scene.rgba == field(input.reversed())!.rgba)
        precondition(scene.rgba == field(input + input)!.rgba)
        precondition(sample(scene,x:100,y:800) == [0,0,0,128])
        let expected = [[255,0,0,128],[0,255,0,128],[0,0,255,128],[0,0,0,1],[0,0,0,255]]
        for z in input {
            precondition(sample(scene,x:z.x,y:z.y) == expected[Int(z.kind)-1])
        }
        precondition(scene.storms.contains(CGPoint(x: 1371, y: 250)))
        precondition(!scene.storms.contains(CGPoint(x: 1380, y: 450)))
        let tied: [Z] = [(350,250,35,5),(350,250,35,4),(350,250,35,3),(350,250,35,1)]
        precondition(field(tied)!.rgba == field(tied.reversed())!.rgba)
        precondition(field([(1,1,30,4),(1,1,30,5)])!.storms.isNull)
        precondition(scene.columns == 256 && scene.rows == 144 && scene.rgba.count == 147456)
        let corner = field([(0,0,52,1),(1600,900,52,3)])!
        precondition(sample(corner,x:0,y:0) == expected[0])
        precondition(sample(corner,x:1599,y:899) == expected[2])
        precondition(WeatherField(width:512,height:512,zones:input)!.rgba.count == 262144)
        var timeline = SnowTimeline()
        precondition(timeline.advance(day:20,epoch:1,replay:false))
        precondition(!timeline.advance(day:20,epoch:1,replay:false))
        precondition(!timeline.advance(day:24,epoch:1,replay:false))
        precondition(timeline.advance(day:22,epoch:1,replay:false))
        precondition(timeline.advance(day:22,epoch:1,replay:true))
        precondition(timeline.advance(day:22,epoch:1,replay:false))
        precondition(timeline.advance(day:22,epoch:2,replay:false))

        var snow = GroundSnow()
        let first: Z = (200,400,52,1), other: Z = (800,400,52,1)
        snow.replace(with:field([first,other]),day:20)
        precondition(snow.rg.isEmpty)
        snow.replace(with:field([other]),day:21)
        func remaining(_ x: Float) -> Int {
            let p = Int(400.0/900*Float(snow.rows))*snow.columns+Int(x/1600*Float(snow.columns))
            return Int(snow.rg[2*p+1])
        }
        precondition(remaining(200) == 18 && remaining(800) == 0)
        precondition(snow.age(on:21) == 0 && snow.age(on:25) == 4)
        snow.replace(with:field([other,(1500,400,52,2)]),day:26)
        precondition(snow.age(on:26) == 5)
        snow.replace(with:nil,day:27)
        precondition(remaining(200) == 12 && remaining(800) == 18 && remaining(400) == 0)
        precondition(snow.rg.count <= 131_072 && snow.age(on:44) == 17 && snow.age(on:45) == nil)
        precondition(snow.age(on:26) == nil)
        snow.forgetDrifts()
        precondition(snow.rg.isEmpty && snow.age(on:27) == nil)
        snow.replace(with:field([(100,100,45,3)]),day:30)
        snow.replace(with:nil,day:35)
        precondition(snow.rg.isEmpty)
        print("PASS two snow zones, independent melt days, pause, rewind, replay, load, no rain residue")
        var clock = WeatherClock()
        clock.tick(10, moving:true)
        clock.tick(10.05, moving:true)
        let before = clock.phase
        precondition(abs(before - 0.05) < 1e-6)
        clock.tick(1000, moving:false)
        clock.tick(2000, moving:true)
        precondition(clock.phase == before)
        clock.tick(2000.02,moving:true)
        precondition(abs(clock.phase - 0.07) < 1e-6)
        clock.suspend()
        clock.tick(9000,moving:true)
        precondition(abs(clock.phase - 0.07) < 1e-6)
        precondition(WeatherClock().phase == 0)
        print("PASS 20 events including 13...20, 5 centre classes, no clear spill, duplicate, order, bad data, corners, tie and clock")
        for n in [0, 3, 20, 180, 3200] {
            let cases: [Z] = (0..<n).map { index in
                let x = Float((index * 631) % 1600)
                let y = Float((index * 233) % 900)
                return (x,y,52,Float(1 + index % 5))
            }
            var elapsed: [Double] = []
            var bytes = 0
            for _ in 0..<21 {
                let start = Date().timeIntervalSinceReferenceDate
                let current = field(cases)
                bytes += current?.rgba.count ?? 0
                elapsed.append(1000 * (Date().timeIntervalSinceReferenceDate - start))
            }
            elapsed.sort()
            print(n,"events, bytes",bytes / 21,"CPU median ms",elapsed[10],"p95",elapsed[19])
        }
    }
}
