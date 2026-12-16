@main enum RidgeContrast708Probe {
    static func main() {
        precondition(RidgeContrastModel.radius(width: 1, height: 12) == 0)
        precondition(RidgeContrastModel.radius(width: 1280, height: 4) == 3)
        precondition(RidgeContrastModel.radius(width: 1280, height: 768) == 8)
        precondition(RidgeContrastModel.radius(width: 4096, height: 2048) == 12)
        for columns in 1...8 {
            for rows in 1...6 {
                let size = columns * rows
                for reach in [0, 1, 16, 17, 49] {
                    let edits = [0, size - 1, columns - 1, size / 2]
                    let margin = (reach + 15) / 16
                    let expected = (0..<size).filter { index in
                        edits.contains { tile in
                            abs(index % columns - tile % columns) <= margin &&
                                abs(index / columns - tile / columns) <= margin
                        }
                    }
                    let tiles = RidgeContrastModel.affectedTiles(indices: edits + [0, -1, size],
                                                                columns: columns, rows: rows, tileSize: 16, reach: reach)
                    precondition(tiles == expected)
                }
            }
        }
        print("PASS short edges and 240 dirty-tile layouts across corners, seams and duplicated edits")
    }
}
