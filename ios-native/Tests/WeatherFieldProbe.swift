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
