import SwiftUI
struct SidewaysPan: View { var begin: (_ start: CGPoint, _ velocity: CGPoint) -> Bool; var move: (_ x: CGFloat) -> Void; var end: (_ x: CGFloat, _ velocity: CGFloat) -> Void; var body: some View { EmptyView() } }
