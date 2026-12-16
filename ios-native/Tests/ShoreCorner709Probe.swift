import Foundation

@main
enum ShoreCorner709Probe {
    typealias Point = SIMD2<Float>
    static func main() {
        let east = Point(1,0), north = Point(0,1)
        func edge(_ a: Point, _ b: Point) -> Point? {
            ShoreCornerSmoother.midpoint(a,b)
        }
        precondition(edge(.zero,north) == nil && edge(east,east) == nil && edge(east,-east) == nil)
        precondition(edge(Point(.nan,1),north) == nil && edge(east,Point(0,.infinity)) == nil)
        precondition(edge(east,0.24*north) == nil)
        let arc = edge(east,north)!
        precondition(arc.x > 0.50 && arc.x <= 0.63 && arc.x == arc.y)
        var count = 0
        for step in 1..<180 {
            let angle = Float(step) * .pi / 180
            let b = Point(cos(angle),sin(angle))
            let gap = hypot(1+b.x,b.y)*0.5
            let mid = edge(east,b)
            precondition(mid == edge(b,east))
            guard let mid else {
                precondition(gap <= 0.35001 || gap >= 0.93999)
                continue
            }
            let weight = mid.y/b.y
            precondition(weight >= 0.49999 && weight <= 0.63001)
            precondition(abs(mid.x - (1+b.x)*weight) < 0.00001)
            precondition(mid.x.isFinite && mid.y.isFinite)
            count += 1
        }
        precondition(count > 80)
        print("PASS shoreline joins",count,"angles, mirrored banks, narrow passages and invalid data")
    }
}
