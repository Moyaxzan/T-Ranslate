import CoreGraphics
import Testing
@testable import TRCore

private func line(_ t: String, x: CGFloat = 10, y: CGFloat, cw: CGFloat = 8, h: CGFloat = 16) -> TextLine {
    TextLine(text: t, box: CGRect(x: x, y: y, width: CGFloat(t.count) * cw, height: h))
}

@Test func mergesWrappedParagraph() {
    let b = BlockGrouper.group([
        line("Your last deployment finished with success but", y: 0),
        line("three tests are still failing. Please review the", y: 24),
        line("Logs before release.", y: 48)])
    #expect(b.count == 1)
}

@Test func keepsMenuItemsApart() {
    #expect(BlockGrouper.group([line("Open", y: 0), line("Save As…", y: 24), line("Print", y: 48)]).count == 3)
}

@Test func keepsColumnsAndListsApart() {
    #expect(BlockGrouper.group([line("Some fairly long column text", y: 0), line("other column", x: 500, y: 24)]).count == 2)
    #expect(BlockGrouper.group([line("1. A first item that is quite long", y: 0), line("2. A second item that is long", y: 24)]).count == 2)
}

@Test func joinsHyphenatedAndCJK() {
    #expect(TextBlock(lines: [line("trans-", y: 0), line("lation", y: 20)]).text == "translation")
    #expect(TextBlock(lines: [line("日本", y: 0), line("語版", y: 20)]).text == "日本語版")
}

@Test func comparesVersions() {
    #expect(Version("v1.10.0")! > Version("1.9")!)
    #expect(Version("1.0")! == Version("1.0.0")!)
    #expect(Version("beta") == nil)
}
