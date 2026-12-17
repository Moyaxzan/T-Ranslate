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

private func style(size: CGFloat, width: CGFloat, top: CGFloat, bottom: CGFloat) -> ImageRenderer.Style {
    .init(ink: RGB(0, 0, 0), fontSize: size, font: { .systemFont(ofSize: $0) }, align: .left,
          area: CGRect(x: 0, y: 100, width: width, height: size * 1.2), baseline: 100 + size, pitch: nil, top: top, bottom: bottom)
}
private let black = CGColor(gray: 0, alpha: 1)

@Test func minimumFontSizeIsReachedWhenThereIsRoom() {
    let l = ImageRenderer.layout("Petit texte", style: style(size: 8, width: 400, top: 60, bottom: 160), minimum: 14, avoiding: [], color: black)
    #expect(l.fontSize == 14)
}

@Test func minimumFontSizeNeverCoversNeighbours() {
    let other = CGRect(x: 0, y: 111, width: 400, height: 10)
    let l = ImageRenderer.layout("Petit texte", style: style(size: 8, width: 400, top: 60, bottom: 160), minimum: 20, avoiding: [other], color: black)
    #expect(!l.rect.intersects(other))
}

@Test func wrapsInsteadOfShrinking() {
    let l = ImageRenderer.layout("Enregistrer les modifications", style: style(size: 15, width: 120, top: 80, bottom: 140), minimum: 0, avoiding: [], color: black)
    #expect(l.lines.count == 2 && l.fontSize > 12)
}
