import SwiftUI

/// A small chord box: strings run top to bottom, low string on the left.
struct ChordDiagramView: View {
    let voicing: Voicing
    var width: CGFloat = 84

    var body: some View {
        Canvas { context, size in
            let n = voicing.frets.count
            let top: CGFloat = 16
            let bottom: CGFloat = 4
            let left: CGFloat = 22
            let right: CGFloat = 8
            let gridWidth = size.width - left - right
            let gridHeight = size.height - top - bottom

            let highest = voicing.highestFret
            let base = highest <= 4 ? 1 : voicing.lowestFret
            let rows = max(4, highest - base + 1)
            let dx = n > 1 ? gridWidth / CGFloat(n - 1) : 0
            let dy = gridHeight / CGFloat(rows)

            for i in 0..<n {
                let x = left + CGFloat(i) * dx
                var path = Path()
                path.move(to: CGPoint(x: x, y: top))
                path.addLine(to: CGPoint(x: x, y: top + gridHeight))
                context.stroke(path, with: .color(.secondary), lineWidth: 1)
            }
            for r in 0...rows {
                let y = top + CGFloat(r) * dy
                var path = Path()
                path.move(to: CGPoint(x: left, y: y))
                path.addLine(to: CGPoint(x: left + gridWidth, y: y))
                let isNut = r == 0 && base == 1
                context.stroke(path, with: .color(isNut ? .primary : .secondary), lineWidth: isNut ? 3 : 1)
            }
            if base > 1 {
                context.draw(Text("\(base)fr").font(.system(size: 9)).foregroundColor(.secondary),
                             at: CGPoint(x: left - 4, y: top + dy / 2), anchor: .trailing)
            }

            let dotRadius = max(3, min(dx, dy) * 0.34)
            for (i, fret) in voicing.frets.enumerated() {
                let x = left + CGFloat(i) * dx
                guard let fret else {
                    context.draw(Text("×").font(.system(size: 11)).foregroundColor(.secondary),
                                 at: CGPoint(x: x, y: top - 8))
                    continue
                }
                if fret == 0 {
                    let ring = CGRect(x: x - 3.5, y: top - 11.5, width: 7, height: 7)
                    context.stroke(Path(ellipseIn: ring), with: .color(.primary), lineWidth: 1)
                    continue
                }
                let row = fret - base
                guard row >= 0, row < rows else { continue }
                let y = top + (CGFloat(row) + 0.5) * dy
                let dot = CGRect(x: x - dotRadius, y: y - dotRadius, width: dotRadius * 2, height: dotRadius * 2)
                context.fill(Path(ellipseIn: dot), with: .color(.accentColor))
            }
        }
        .frame(width: width, height: width * 1.2)
        .accessibilityLabel("Chord shape \(voicing.text)")
    }
}
