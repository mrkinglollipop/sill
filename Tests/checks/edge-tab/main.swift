// The Edge tab's rules on their own (iOSClient/EdgeTabPolicy.swift): tap or drag at 8 pt, snapping to the
// nearest safe edge, remembered places per layout, safe spots clear of the camera, the fold, rounded corners,
// the home indicator and the keyboard, the menu and Screens panel beside the tab, touch ownership, the idle
// fade, and the Screens list and switching steps.
import CoreGraphics
import Foundation

var failures = 0
var checks = 0
func check(_ ok: Bool, _ what: @autoclosure () -> String) {
    checks += 1
    if !ok {
        failures += 1
        if failures <= 80 { print("FAIL " + what()) }
    }
}
func near(_ a: CGFloat, _ b: CGFloat, _ tol: CGFloat = 0.01) -> Bool { abs(a - b) <= tol }
func near(_ a: CGPoint, _ b: CGPoint, _ tol: CGFloat = 0.01) -> Bool { near(a.x, b.x, tol) && near(a.y, b.y, tol) }

// MARK: - Constants (the approved mockup)

check(EdgeTab.target == 44, "the touch target is 44 pt")
check(EdgeTab.half == 22 && EdgeTab.edgeInset == 10 && EdgeTab.margin == 32, "the target's centre sits 32 pt from an edge")
check(EdgeTab.dragTravel == 8, "8 pt of travel is a drag")
check(EdgeTab.idleDelay == 3.5 && EdgeTab.fadeSeconds == 0.2, "the fill fades after 3.5 s idle over 200 ms")
check(EdgeTab.menuGap == 7 && EdgeTab.menuCorner == 16 && EdgeTab.rowHeight >= 44, "menu gap, corner and 44 pt rows")
check(EdgeTab.panelWidth == 260 && EdgeTab.defaultPlace == EdgeTab.Place(edge: .right, fraction: 0.70), "panel 260 wide, default right 70%")

// MARK: - Places: encode, decode, clamp, store

let places: [EdgeTab.Place] = [EdgeTab.Place(edge: .left, fraction: 0.5), EdgeTab.Place(edge: .right, fraction: 0.7),
                               EdgeTab.Place(edge: .top, fraction: 0.06), EdgeTab.Place(edge: .bottom, fraction: 0.94)]
for p in places {
    check(EdgeTab.Place(encoded: p.encoded) == p, "\(p.edge) \(p.fraction) survives its stored form \(p.encoded)")
}
check(EdgeTab.Place(encoded: "left:0.25") == EdgeTab.Place(edge: .left, fraction: 0.25), "reads a stored place")
check(EdgeTab.Place(encoded: "up:0.5") == nil, "an unknown edge is no place")
check(EdgeTab.Place(encoded: "left:") == nil && EdgeTab.Place(encoded: "") == nil && EdgeTab.Place(encoded: "left:nan") == nil, "malformed is no place")
check(EdgeTab.Place(edge: .right, fraction: 0.99).kept.fraction == 0.94 && EdgeTab.Place(edge: .left, fraction: -3).kept.fraction == 0.06, "fractions are kept 0.06…0.94")
check(EdgeTab.Place(encoded: "right:0.999")?.fraction == 0.94 && EdgeTab.Place(encoded: "left:-0.5")?.fraction == 0.06, "a stored fraction out of range is clamped")
check(EdgeTab.Place(edge: .top, fraction: .nan).kept.fraction == 0.70, "a non-finite fraction takes the default")
check(EdgeTab.storedPlace(nil) == EdgeTab.defaultPlace && EdgeTab.storedPlace("junk") == EdgeTab.defaultPlace, "nothing kept is the default")
check(EdgeTab.storedPlace("top:0.4000") == EdgeTab.Place(edge: .top, fraction: 0.4), "the kept place is read back")
check(EdgeTab.layoutKey(pose: "closed-upright", size: CGSize(width: 466, height: 678), isPad: false) == "duo-closed-upright", "the Duo's pose is its own layout")
check(EdgeTab.layoutKey(pose: "flat-portrait", size: CGSize(width: 669, height: 951), isPad: false) == "duo-flat-portrait", "each pose its own")
check(EdgeTab.layoutKey(pose: "unknown", size: CGSize(width: 402, height: 874), isPad: false) == "phone-portrait", "an iPhone upright")
check(EdgeTab.layoutKey(pose: nil, size: CGSize(width: 874, height: 402), isPad: false) == "phone-landscape", "an iPhone on its side")
check(EdgeTab.layoutKey(pose: "unknown", size: CGSize(width: 1032, height: 1376), isPad: true) == "pad-portrait", "an iPad upright")
check(EdgeTab.layoutKey(pose: nil, size: CGSize(width: 1376, height: 1032), isPad: true) == "pad-landscape", "an iPad on its side")
check(EdgeTab.storeKey("duo-flat-portrait") == "Sill.edgeTabPlace.duo-flat-portrait", "the storage key is per layout")
check(EdgeTab.storeKey("pad-portrait") != EdgeTab.storeKey("phone-portrait"), "devices and layouts do not share a place")
let layouts = ["duo-closed-upright", "duo-closed-side", "duo-flat-portrait", "duo-flat-landscape", "duo-book", "duo-laptop", "phone-portrait", "phone-landscape", "pad-portrait", "pad-landscape"]
check(Set(layouts.map(EdgeTab.storeKey)).count == layouts.count, "every layout has a key of its own")

// MARK: - Bounds and keep-outs

let cover = EdgeTab.Field(screen: CGSize(width: 466, height: 678), insets: EdgeTab.Insets(top: 0, left: 0, bottom: 34, right: 84),
                          picture: CGRect(x: 0, y: 193.5, width: 466, height: 290), keepOuts: [])
let coverB = EdgeTab.bounds(cover)
check(coverB.left == 32 && coverB.right == 434 && coverB.top == 32 && coverB.bottom == 646, "bounds are 32 pt in from every screen edge")
let kB = EdgeTab.Field(screen: CGSize(width: 466, height: 678), keyboard: CGRect(x: 0, y: 400, width: 466, height: 278))
let kBB = EdgeTab.bounds(kB)
check(kBB.top == 32 && kBB.bottom == 400 - 32, "the centre bounds end 32 pt above the keyboard (10 pt from the target's foot)")
check(kBB.left == 32 && kBB.right == 434, "a keyboard changes no side")
let tallK = EdgeTab.Field(screen: CGSize(width: 402, height: 874), keyboard: CGRect(x: 0, y: 20, width: 402, height: 854))
check(EdgeTab.bounds(tallK).top == EdgeTab.bounds(tallK).bottom, "a keyboard covering nearly all leaves an empty but ordered bound")

let kOS = EdgeTab.keepOuts(screen: CGSize(width: 402, height: 874), insets: EdgeTab.Insets(top: 62, left: 0, bottom: 34, right: 0),
                           camera: [], island: CGRect(x: 138, y: 11, width: 126, height: 37), fold: nil,
                           keyboard: CGRect(x: 0, y: 520, width: 402, height: 354))
check(kOS.count == 4, "an iPhone upright: the island, the top band, the home indicator's band and the keyboard (4 keep-outs, got \(kOS.count))")
check(kOS.contains(CGRect(x: 0, y: 840, width: 402, height: 34)), "the home indicator's band is kept clear of")
check(kOS.contains(CGRect(x: 0, y: 520, width: 402, height: 354)), "the keyboard is kept clear of")
let kLand = EdgeTab.keepOuts(screen: CGSize(width: 874, height: 402), insets: EdgeTab.Insets(top: 0, left: 62, bottom: 21, right: 62))
check(kLand.contains(CGRect(x: 0, y: 0, width: 62, height: 62)) && kLand.contains(CGRect(x: 812, y: 340, width: 62, height: 62)), "a phone on its side: the four rounded corners")
check(kLand.contains(CGRect(x: 0, y: 381, width: 874, height: 21)), "the home indicator's band sideways")
let kZero = EdgeTab.keepOuts(screen: CGSize(width: 400, height: 800), insets: EdgeTab.Insets(top: 0, left: 0, bottom: 0, right: 84),
                             camera: [.zero, CGRect(x: 10, y: 10, width: 0, height: 5)], island: nil, fold: nil, keyboard: nil)
check(kZero.isEmpty, "one-sided safe area and empty rects add no keep-out")
let foldLand = EdgeTab.foldBand(screen: CGSize(width: 951, height: 669))
check(foldLand == CGRect(x: 455.5, y: 0, width: 40, height: 669), "the fold band down the longer side sideways (got \(foldLand))")
let foldUp = EdgeTab.foldBand(screen: CGSize(width: 669, height: 951))
check(foldUp == CGRect(x: 0, y: 455.5, width: 669, height: 40), "the fold band across the longer side upright (got \(foldUp))")

// MARK: - Safe places

let coverKeep = EdgeTab.keepOuts(screen: cover.screen, insets: cover.insets,
                                 camera: [CGRect(x: 399.7, y: 29.3, width: 37, height: 37), CGRect(x: 384, y: 0, width: 82, height: 84)])
var coverField = cover
coverField.keepOuts = coverKeep
let dCover = EdgeTab.placement(stored: nil, field: coverField, portrait: true)
check(dCover.edge == .right, "upright by default the tab rests on the right edge")
let belowPicture = EdgeTab.rect(at: dCover.center)
check(near(dCover.center.y, 193.5 + 290 + 31), "upright it rests in the black bar under the picture, 9 pt clear of it and half the target (got \(dCover.center.y))")
check(!EdgeTab.overlaps(belowPicture, cover.picture), "that place is clear of the picture")
check(!coverKeep.contains { EdgeTab.overlaps(belowPicture, $0) }, "and clear of the camera and the home indicator")
check(EdgeTab.isSafe(dCover.center, in: coverB, avoiding: coverKeep), "and inside the bounds")

// Landscape: no lower black bar rule; the default stays right edge at 70%.
let land = EdgeTab.Field(screen: CGSize(width: 678, height: 466), insets: EdgeTab.Insets(top: 0, left: 84, bottom: 34, right: 0),
                         picture: CGRect(x: 0, y: 16.5, width: 678, height: 422))
var landField = land
landField.keepOuts = EdgeTab.keepOuts(screen: land.screen, insets: land.insets, camera: [CGRect(x: 29.3, y: 29.3, width: 37, height: 37), CGRect(x: 0, y: 0, width: 84, height: 82)])
let dLand = EdgeTab.placement(stored: nil, field: landField, portrait: false)
check(dLand.edge == .right && near(dLand.center.x, 678 - 32), "landscape rests on the right edge at the 10 pt inset")
check(near(dLand.center.y, 32 + (466 - 32 - 32) * 0.70), "and at 70% down")
check(!landField.keepOuts.contains { EdgeTab.overlaps(EdgeTab.rect(at: dLand.center), $0) }, "clear of the camera box and home indicator")
let dLandPortrait = EdgeTab.placement(stored: nil, field: landField, portrait: true)
check(near(dLandPortrait.center.y, 32 + (466 - 32 - 32) * 0.70), "with no black bar under a short picture the lower-bar rule does not move it")

// A picture whose black bar below is too short for the tab: no move.
var shortBar = coverField
shortBar.picture = CGRect(x: 0, y: 250, width: 466, height: 370)   // bottom 620, room bottom 644: gap 24
let dShort = EdgeTab.placement(stored: nil, field: shortBar, portrait: true)
check(near(dShort.center.y, 32 + (646 - 32) * 0.70), "a bar under 58 pt does not take the default")

// A stored place is honored, and mapped within the bounds.
let storedLeft = EdgeTab.Place(edge: .left, fraction: 0.25)
let dLeft = EdgeTab.placement(stored: storedLeft, field: coverField, portrait: true)
check(dLeft.edge == .left && near(dLeft.center.x, 32), "a remembered left place is on the left edge")
check(near(dLeft.center.y, 32 + (646 - 32) * 0.25), "at its fraction of the bounds")
let dStoredDefault = EdgeTab.placement(stored: EdgeTab.Place(edge: .right, fraction: 0.70), field: coverField, portrait: true)
check(dStoredDefault.edge == .right && near(dStoredDefault.center.y, 32 + (646 - 32) * 0.70), "a remembered right-edge 70% place is 70% down, not the lower bar")

// The keyboard moves the tab above it, and taking the keyboard away returns it to its remembered place.
let withKeyboard = EdgeTab.Field(screen: cover.screen, insets: cover.insets, picture: cover.picture, keepOuts: coverKeep,
                                 keyboard: CGRect(x: 0, y: 430, width: 466, height: 248))
let kKeep = coverKeep + [withKeyboard.keyboard!]
let dK = EdgeTab.placement(stored: EdgeTab.Place(edge: .right, fraction: 0.70), field: withKeyboard, portrait: true)
check(dK.center.y <= 430 - 10 - 22 + 0.001, "the tab sits above the keyboard (centre \(dK.center.y))")
check(!EdgeTab.overlaps(EdgeTab.rect(at: dK.center), withKeyboard.keyboard!), "clear of the keyboard's frame")
check(near(EdgeTab.placement(stored: EdgeTab.Place(edge: .right, fraction: 0.70), field: coverField, portrait: true).center.y,
           EdgeTab.center(for: EdgeTab.Place(edge: .right, fraction: 0.70), in: coverB).y), "with the keyboard gone it returns to its remembered place")
let dKStored = EdgeTab.placement(stored: EdgeTab.Place(edge: .bottom, fraction: 0.5), field: withKeyboard, portrait: true)
check(!EdgeTab.overlaps(EdgeTab.rect(at: dKStored.center), withKeyboard.keyboard!), "a bottom place is above the keyboard too")

// On the edge, a camera or fold slides the tab along the edge rather than off it.
let topRight = EdgeTab.Place(edge: .right, fraction: 0.0)   // clamped to 0.06
let pushed = EdgeTab.placement(stored: topRight, field: coverField, portrait: true)
check(pushed.edge == .right && near(pushed.center.x, 434), "the camera at the cover's top corner keeps the tab on the right edge")
check(!coverKeep.contains { EdgeTab.overlaps(EdgeTab.rect(at: pushed.center), $0) }, "the pushed place is clear of the camera and home indicator")
check(pushed.center.y >= 84 + 22 - 0.001, "it slides below the camera's box (got \(pushed.center.y))")
check(pushed.center.y <= 106 + 0.001, "to the nearest clear place (got \(pushed.center.y))")

let duoInner = EdgeTab.Field(screen: CGSize(width: 669, height: 951), insets: EdgeTab.Insets(top: 0, left: 0, bottom: 34, right: 0),
                             picture: CGRect(x: 0, y: 243.5, width: 669, height: 430))
var duoInnerField = duoInner
duoInnerField.keepOuts = EdgeTab.keepOuts(screen: duoInner.screen, insets: duoInner.insets, camera: [CGRect(x: 22.4, y: 230.4, width: 39.5, height: 62)],
                                          fold: EdgeTab.foldBand(screen: duoInner.screen))
let onFold = EdgeTab.placement(stored: EdgeTab.Place(edge: .right, fraction: 0.5), field: duoInnerField, portrait: true)
check(onFold.edge == .right && near(onFold.center.x, 669 - 32), "a place on the fold stays on the right edge")
check(!EdgeTab.overlaps(EdgeTab.rect(at: onFold.center), EdgeTab.foldBand(screen: duoInner.screen)), "and slides off the fold")
check(!EdgeTab.overlaps(EdgeTab.rect(at: onFold.center), duoInnerField.keepOuts[0]), "and clear of the inner camera")

var islandField = EdgeTab.Field(screen: CGSize(width: 402, height: 874), insets: EdgeTab.Insets(top: 62, left: 0, bottom: 34, right: 0),
                                picture: CGRect(x: 0, y: 150, width: 402, height: 226))
islandField.keepOuts = EdgeTab.keepOuts(screen: islandField.screen, insets: islandField.insets, island: CGRect(x: 138, y: 11, width: 126, height: 37))
let topMid = EdgeTab.placement(stored: EdgeTab.Place(edge: .top, fraction: 0.5), field: islandField, portrait: true)
check(topMid.edge == .top, "a top-edge place stays on the top edge")
check(!islandField.keepOuts.contains { EdgeTab.overlaps(EdgeTab.rect(at: topMid.center), $0) }, "and clear of the island and top band")
check(topMid.center.y >= 62 + 22 - 0.001, "below the top safe area (got \(topMid.center.y))")

var sideField = EdgeTab.Field(screen: CGSize(width: 874, height: 402), insets: EdgeTab.Insets(top: 0, left: 62, bottom: 21, right: 62),
                              picture: CGRect(x: 62, y: 0, width: 750, height: 370))
sideField.keepOuts = EdgeTab.keepOuts(screen: sideField.screen, insets: sideField.insets)
let sideTopLeft = EdgeTab.placement(stored: EdgeTab.Place(edge: .left, fraction: 0.0), field: sideField, portrait: false)
check(!sideField.keepOuts.contains { EdgeTab.overlaps(EdgeTab.rect(at: sideTopLeft.center), $0) }, "on its side a left-edge tab keeps clear of the corner and home indicator")
check(sideTopLeft.center.y >= 62 + 22 - 0.001, "it sits below the corner's clear square (got \(sideTopLeft.center.y))")

// Random safe fields: an existing safe place is always found, and clear of every keep-out.
var rng = SystemRandomNumberGenerator()
var safeFound = 0, safeCases = 0
for _ in 0..<800 {
    let w = CGFloat.random(in: 320...1400, using: &rng), h = CGFloat.random(in: 320...1400, using: &rng)
    let screen = CGSize(width: w, height: h)
    var keep: [CGRect] = []
    for _ in 0..<Int.random(in: 0...3, using: &rng) {
        keep.append(CGRect(x: CGFloat.random(in: 0...w, using: &rng), y: CGFloat.random(in: 0...h, using: &rng),
                           width: CGFloat.random(in: 20...min(160, w), using: &rng), height: CGFloat.random(in: 20...min(160, h), using: &rng)))
    }
    if Bool.random(using: &rng) { keep.append(CGRect(x: 0, y: h - 34, width: w, height: 34)) }
    if Bool.random(using: &rng) { keep.append(CGRect(x: 0, y: 0, width: w, height: 59)) }
    let field = EdgeTab.Field(screen: screen, picture: .zero, keepOuts: keep)
    let b = EdgeTab.bounds(field)
    let place = EdgeTab.Place(edge: EdgeTab.Edge.allCases.randomElement(using: &rng)!, fraction: Double.random(in: 0...1, using: &rng))
    let p = EdgeTab.placement(stored: place, field: field, portrait: h > w)
    check(b.contains(p.center), "a placed centre is inside the bounds, \(screen) \(place)")
    check(p.place.edge == place.kept.edge && abs(p.place.fraction - place.kept.fraction) < 0.0001, "the stored place is the place reported")
    safeCases += 1
    // Is there any safe centre at all? (Sample the bounds grid.)
    var anySafe = false
    var gy = b.top
    while gy <= b.bottom + 0.01 && !anySafe {
        var gx = b.left
        while gx <= b.right + 0.01 && !anySafe {
            if EdgeTab.isSafe(CGPoint(x: gx, y: gy), in: b, avoiding: keep) { anySafe = true }
            gx += 11
        }
        gy += 11
    }
    if anySafe {
        safeFound += 1
        check(EdgeTab.isSafe(p.center, in: b, avoiding: keep), "with a safe place somewhere, the placed centre is safe: \(screen) keep \(keep) place \(place) got \(p.center)")
    }
}
check(safeFound > 300, "the random fields had safe places to find (\(safeFound) of \(safeCases))")
_ = safeCases

// nearestSafe: clamped when clear, pushed out of a hole to the nearest safe side, corners clear.
let nb = EdgeTab.Bounds(left: 32, right: 868, top: 32, bottom: 838)
let hole = CGRect(x: 200, y: 200, width: 100, height: 100)
check(EdgeTab.nearestSafe(CGPoint(x: 5, y: 5), in: nb, avoiding: []) == CGPoint(x: 32, y: 32), "nearestSafe clamps to the bounds")
check(EdgeTab.nearestSafe(CGPoint(x: 300, y: 300), in: nb, avoiding: []) == CGPoint(x: 300, y: 300), "a safe point stays")
let moved = EdgeTab.nearestSafe(CGPoint(x: 250, y: 250), in: nb, avoiding: [hole])
check(EdgeTab.isSafe(moved, in: nb, avoiding: [hole]), "a point inside a hole moves out")
check(moved.x == 200 - 22 || moved.x == 300 + 22 || moved.y == 200 - 22 || moved.y == 300 + 22, "to the nearest side of it (\(moved))")
let corner = EdgeTab.nearestSafe(CGPoint(x: 100, y: 100), in: nb, avoiding: [hole, CGRect(x: 0, y: 0, width: 120, height: 120)])
check(EdgeTab.isSafe(corner, in: nb, avoiding: [hole, CGRect(x: 0, y: 0, width: 120, height: 120)]), "clear of two overlapping keep-outs")
check(EdgeTab.nearestSafe(CGPoint(x: 0, y: 0), in: nb, avoiding: [CGRect(x: 0, y: 0, width: 1000, height: 1000)]) == CGPoint(x: 32, y: 32), "nothing safe is the clamped point")

// MARK: - Snapping

let sb = EdgeTab.Bounds(left: 32, right: 434, top: 32, bottom: 646)
check(EdgeTab.snap(CGPoint(x: 40, y: 300), in: sb) == EdgeTab.Place(edge: .left, fraction: Double(300 - 32) / 614), "a drop near the left edge snaps left at that height")
check(EdgeTab.snap(CGPoint(x: 420, y: 300), in: sb).edge == .right, "a drop near the right edge snaps right")
check(EdgeTab.snap(CGPoint(x: 200, y: 40), in: sb).edge == .top, "a drop near the top snaps top")
check(EdgeTab.snap(CGPoint(x: 200, y: 640), in: sb).edge == .bottom, "a drop near the bottom snaps bottom")
let fRight = EdgeTab.snap(CGPoint(x: 420, y: 300), in: sb).fraction
check(near(CGFloat(fRight), (300 - 32) / 614), "the fraction is the place along the edge")
let fBottom = EdgeTab.snap(CGPoint(x: 200, y: 640), in: sb).fraction
check(near(CGFloat(fBottom), (200 - 32) / 402), "a horizontal edge counts along x")
check(EdgeTab.snap(CGPoint(x: -100, y: -100), in: sb).edge == .left && EdgeTab.snap(CGPoint(x: -100, y: -100), in: sb).fraction == 0.06, "a drop outside the bounds clamps and keeps the fraction in range")
check(EdgeTab.snap(CGPoint(x: 9999, y: 9999), in: sb) == EdgeTab.Place(edge: .right, fraction: 0.94), "far bottom right snaps right at 0.94")
check(EdgeTab.snap(CGPoint(x: 32, y: 32), in: sb).edge == .left && EdgeTab.snap(CGPoint(x: 434, y: 32), in: sb).edge == .right, "equal distances keep the order left, right, top, bottom")
for _ in 0..<1000 {
    let p = CGPoint(x: CGFloat.random(in: -200...700), y: CGFloat.random(in: -200...900))
    let s = EdgeTab.snap(p, in: sb)
    check((EdgeTab.minFraction...EdgeTab.maxFraction).contains(s.fraction), "a snap's fraction stays 0.06…0.94")
    let c = EdgeTab.center(for: s, in: sb)
    check(sb.contains(c), "a snapped place is on the bounds")
    let edge = s.edge
    let onEdge = edge == .left ? near(c.x, sb.left) : edge == .right ? near(c.x, sb.right) : edge == .top ? near(c.y, sb.top) : near(c.y, sb.bottom)
    check(onEdge, "a snapped place is on its edge")
}

// MARK: - Drag: tap under 8 pt, drag from 8 pt, snaps on release

let start = CGPoint(x: 420, y: 300)
let startCenter = CGPoint(x: 434, y: 300)
var tap = EdgeTab.Drag(start: start, startCenter: startCenter, bounds: sb)
_ = tap.move(to: CGPoint(x: start.x - 7.9, y: start.y + 0.1), bounds: sb, avoiding: [])
check(!tap.dragging && tap.point == startCenter && tap.snapped(in: sb) == nil, "7.9 pt of travel is still a tap and does not move the tab")
_ = tap.move(to: start, bounds: sb, avoiding: [])
check(tap.snapped(in: sb) == nil, "a lift at the start is a tap")
var drag = EdgeTab.Drag(start: start, startCenter: startCenter, bounds: sb)
_ = drag.move(to: CGPoint(x: start.x - 5, y: start.y), bounds: sb, avoiding: [])
check(!drag.dragging, "5 pt is not yet a drag")
_ = drag.move(to: CGPoint(x: start.x - 8, y: start.y), bounds: sb, avoiding: [])
check(drag.dragging, "exactly 8 pt is a drag")
_ = drag.move(to: CGPoint(x: start.x - 8, y: start.y + 6), bounds: sb, avoiding: [])
check(drag.dragging, "along the diagonal, 10 pt is a drag")
var diag = EdgeTab.Drag(start: start, startCenter: startCenter, bounds: sb)
_ = diag.move(to: CGPoint(x: start.x - 6, y: start.y + 6), bounds: sb, avoiding: [])
check(diag.dragging, "a 45° move of 8.49 pt is a drag")
_ = diag.move(to: CGPoint(x: start.x, y: start.y), bounds: sb, avoiding: [])
check(diag.dragging && diag.snapped(in: sb) != nil, "once a drag, returning to the start is still a drag")
var follow = EdgeTab.Drag(start: start, startCenter: startCenter, bounds: sb)
let movedTo = follow.move(to: CGPoint(x: start.x - 300, y: start.y + 10), bounds: sb, avoiding: [])
check(near(movedTo, CGPoint(x: 134, y: 310)), "the tab follows the finger's travel from where it began (got \(movedTo))")
check(near(CGPoint(x: 134, y: 310), sb.clamped(movedTo)), "and stays inside the bounds")
let snap = follow.snapped(in: sb)
check(snap?.edge == .left && near(CGFloat(snap?.fraction ?? 0), (310 - 32) / 614), "letting go snaps to the edge nearest the drop")
let droppedAtEdge = follow.move(to: CGPoint(x: 0, y: 310), bounds: sb, avoiding: [])
check(near(droppedAtEdge.x, sb.left), "dragging past an edge clamps the tab at it (got \(droppedAtEdge) at \(sb))")
check(follow.snapped(in: sb)?.edge == .left, "and it snaps there")
var avoidDrag = EdgeTab.Drag(start: start, startCenter: startCenter, bounds: sb)
let aroundHole = avoidDrag.move(to: CGPoint(x: start.x - 234, y: start.y - 50), bounds: sb, avoiding: [hole])
check(EdgeTab.isSafe(aroundHole, in: sb, avoiding: [hole]), "a dragged tab keeps clear of a keep-out")
check(avoidDrag.snapped(in: sb) != nil, "a dragged tab snaps at its lift")

// MARK: - Touch ownership

let tabRect = CGRect(x: 10, y: 493, width: 44, height: 44)         // left edge, mid height
let menuRect = CGRect(x: 61, y: 400, width: 120, height: 184)
let panelRect = CGRect(x: 100, y: 300, width: 260, height: 200)
check(EdgeTab.hit(CGPoint(x: 20, y: 500), tab: tabRect) == .tab, "a touch landing on the tab is the tab's")
check(EdgeTab.hit(CGPoint(x: 10, y: 493), tab: tabRect) == .tab && EdgeTab.hit(CGPoint(x: 53.9, y: 536.9), tab: tabRect) == .tab, "the whole 44 × 44 is the tab's")
check(EdgeTab.hit(CGPoint(x: 54.1, y: 500), tab: tabRect) == .mac, "a point just beside it is the Mac's")
check(EdgeTab.hit(CGPoint(x: 70, y: 410), tab: tabRect, menu: menuRect, shield: true) == .menu, "a touch on the menu is the menu's")
check(EdgeTab.hit(CGPoint(x: 200, y: 500), tab: tabRect, menu: menuRect, shield: true) == .shield, "with the menu open, a touch outside it is the shield's, never the Mac's")
check(EdgeTab.hit(CGPoint(x: 20, y: 500), tab: tabRect, menu: menuRect, shield: true) == .tab, "the tab stays the tab's while its menu is open")
check(EdgeTab.hit(CGPoint(x: 120, y: 320), tab: tabRect, panel: panelRect, shield: true) == .panel, "the panel's")
check(EdgeTab.hit(landedAt: CGPoint(x: 300, y: 200), movedTo: CGPoint(x: 20, y: 500), tab: tabRect) == .mac, "a touch that began on the picture and passed over the tab is still the Mac's")
check(EdgeTab.hit(landedAt: CGPoint(x: 20, y: 500), movedTo: CGPoint(x: 300, y: 200), tab: tabRect) == .tab, "a touch that began on the tab stays the tab's even if it leaves it")
check(EdgeTab.claims(CGPoint(x: 10, y: 493), tab: tabRect) && EdgeTab.claims(CGPoint(x: 20, y: 500), tab: tabRect), "the swipe in lets go at once for a landing on a tab at the left edge")
check(EdgeTab.claims(CGPoint(x: 70, y: 410), tab: tabRect, menu: menuRect), "and on its menu")
check(EdgeTab.claims(CGPoint(x: 120, y: 320), tab: tabRect, panel: panelRect), "and on its panel")
check(!EdgeTab.claims(CGPoint(x: 54.1, y: 500), tab: tabRect) && !EdgeTab.claims(CGPoint(x: 200, y: 500), tab: tabRect, menu: menuRect), "the left-edge swipe still works beside the tab and over the shield")
// A touch landing inside the tab's 24 pt band on the left edge, outside the tab, is still a swipe in's.
var swipe = EdgeSwipe()
check(!EdgeTab.claims(CGPoint(x: 10, y: 600), tab: tabRect), "the left edge beside the tab is not the tab's")
check(swipe.began(x: 10, y: 600, t: 0, band: EdgeSwipe.band) == .undecided && swipe.moved(x: 40, y: 600, t: 0.05) == .swipe, "a swipe in from the left edge beside a left-edge tab still brings the controls")
var onTab = EdgeSwipe()
check(onTab.began(x: 10, y: 500, t: 0, band: EdgeSwipe.band) == .undecided, "without the claim the swipe in would hold a touch on the tab")
check(onTab.moved(x: 40, y: 500, t: 0.05) == .swipe, "and judge it a swipe in when dragged right 30 pt")

// MARK: - The idle fade

check(!EdgeTab.idles(open: false, panelOpen: false, dragging: false, restingFor: 3.49), "no fade before 3.5 s")
check(EdgeTab.idles(open: false, panelOpen: false, dragging: false, restingFor: 3.5), "the fill fades at 3.5 s idle")
check(EdgeTab.idles(open: false, panelOpen: false, dragging: false, restingFor: 100), "and stays faded")
check(!EdgeTab.idles(open: true, panelOpen: false, dragging: false, restingFor: 10), "no fade while the menu is open")
check(!EdgeTab.idles(open: false, panelOpen: true, dragging: false, restingFor: 10), "no fade while the Screens panel is open")
check(!EdgeTab.idles(open: false, panelOpen: false, dragging: true, restingFor: 10), "no fade while dragged")

// MARK: - The menu beside the thumb

let menuSizes: [EdgeTab.MenuVariant: CGSize] = [.list: CGSize(width: 118, height: 184), .compact: CGSize(width: 148, height: 96), .tray: CGSize(width: 300, height: 63)]
let bigField = EdgeTab.Field(screen: CGSize(width: 951, height: 669), insets: EdgeTab.Insets(top: 0, left: 0, bottom: 34, right: 0), picture: .zero)
var bigF = bigField
bigF.keepOuts = EdgeTab.keepOuts(screen: bigField.screen, insets: bigField.insets, camera: [CGRect(x: 658.6, y: 22.4, width: 62, height: 39.5)], fold: EdgeTab.foldBand(screen: bigField.screen))
let rightTab = CGPoint(x: 951 - 32, y: 400)
let menuR = EdgeTab.menu(tabCenter: rightTab, edge: .right, field: bigF, sizes: menuSizes)
check(menuR?.variant == .list, "a roomy screen takes the one-column list")
check(menuR != nil && menuR!.frame.maxX <= rightTab.x - EdgeTab.half - EdgeTab.menuGap + 0.001, "on the right edge the menu opens to the tab's left (maxX \(menuR?.frame.maxX ?? -1))")
check(menuR != nil && near(menuR!.frame.midY, rightTab.y, 0.5), "beside the thumb, vertically centred on the tab")
check(menuR != nil && !EdgeTab.overlaps(menuR!.frame, EdgeTab.rect(at: rightTab)), "and clear of the tab")
check(menuR != nil && !bigF.keepOuts.contains { EdgeTab.overlaps(menuR!.frame, $0) }, "clear of the camera, fold and home indicator")
check(menuR != nil && EdgeTab.area(bigF).contains(menuR!.frame), "inside the area")
let leftTab = CGPoint(x: 32, y: 400)
let menuL = EdgeTab.menu(tabCenter: leftTab, edge: .left, field: bigF, sizes: menuSizes)
check(menuL != nil && menuL!.frame.minX >= leftTab.x + EdgeTab.half + EdgeTab.menuGap - 0.001, "on the left edge the menu opens to the tab's right")
check(menuL != nil && !EdgeTab.overlaps(menuL!.frame, EdgeTab.rect(at: leftTab)), "and clear of it")
let topTab = CGPoint(x: 300, y: 32)
let menuT = EdgeTab.menu(tabCenter: topTab, edge: .top, field: bigF, sizes: menuSizes)
check(menuT != nil && menuT!.frame.minY >= topTab.y + EdgeTab.half + EdgeTab.menuGap - 0.001, "on the top edge the menu opens below")
let bottomTab = CGPoint(x: 300, y: 669 - 32)
let menuB = EdgeTab.menu(tabCenter: bottomTab, edge: .bottom, field: bigF, sizes: menuSizes)
check(menuB != nil && menuB!.frame.maxY <= bottomTab.y - EdgeTab.half - EdgeTab.menuGap + 0.001, "on the bottom edge the menu opens above")

// The menu avoids the camera box at the cover's top right and the fold on the Duo's inner display.
let coverMenuTab = CGPoint(x: 434, y: 140)
let menuCover = EdgeTab.menu(tabCenter: coverMenuTab, edge: .right, field: coverField, sizes: menuSizes)
check(menuCover != nil, "a menu opens on the cover")
check(menuCover.map { m in !coverKeep.contains { EdgeTab.overlaps(m.frame, $0) } } ?? false, "clear of the camera box and home indicator")
check(menuCover.map { !EdgeTab.overlaps($0.frame, EdgeTab.rect(at: coverMenuTab)) } ?? false, "and of the tab")
let menuDuo = EdgeTab.menu(tabCenter: CGPoint(x: 919, y: 333), edge: .right, field: bigF, sizes: menuSizes)
check(menuDuo.map { m in !EdgeTab.overlaps(m.frame, EdgeTab.foldBand(screen: bigField.screen)) } ?? false, "clear of the fold band")

// Short room takes the compact menu, very short the tray.
var shortField = bigF
shortField.keyboard = CGRect(x: 0, y: 200, width: 951, height: 469)
let shortMenu = EdgeTab.menu(tabCenter: CGPoint(x: 32, y: 120), edge: .left, field: shortField, sizes: menuSizes)
check(shortMenu?.variant == .compact, "under 193 pt of room the compact two-column menu is tried first (got \(String(describing: shortMenu?.variant)))")
check(shortMenu.map { m in !EdgeTab.overlaps(m.frame, shortField.keyboard!) && EdgeTab.area(shortField).contains(m.frame) } ?? false, "the compact menu is inside the area above the keyboard")
check(shortMenu.map { !EdgeTab.overlaps($0.frame, EdgeTab.rect(at: CGPoint(x: 32, y: 120))) } ?? false, "and clear of the tab")
var tiny = bigF
tiny.keyboard = CGRect(x: 0, y: 150, width: 951, height: 519)
let tinyMenu = EdgeTab.menu(tabCenter: CGPoint(x: 32, y: 100), edge: .left, field: tiny, sizes: menuSizes)
check(tinyMenu == nil || (tinyMenu!.frame.minY >= 0 && tinyMenu!.frame.maxY <= 150 + 0.001), "a menu never reaches the keyboard")
let narrow = EdgeTab.Field(screen: CGSize(width: 320, height: 568), insets: EdgeTab.Insets(top: 20, left: 0, bottom: 0, right: 0), picture: .zero)
let narrowSizes: [EdgeTab.MenuVariant: CGSize] = [.list: CGSize(width: 118, height: 184), .compact: CGSize(width: 148, height: 96), .tray: CGSize(width: 300, height: 63)]
let narrowMenu = EdgeTab.menu(tabCenter: CGPoint(x: 32, y: 300), edge: .left, field: narrow, sizes: narrowSizes)
check(narrowMenu != nil && narrowMenu!.frame.minX >= 7 && narrowMenu!.frame.maxX <= 320 - 7 + 0.001, "a narrow screen keeps the menu inside its edges")
// The tray fits a short wide room, and its width is capped at 310 or the area.
var trayRoom = bigF
trayRoom.keyboard = CGRect(x: 0, y: 150, width: 951, height: 519)
let trayOnly: [EdgeTab.MenuVariant: CGSize] = [.compact: CGSize(width: 400, height: 120), .list: CGSize(width: 118, height: 184), .tray: CGSize(width: 400, height: 63)]
let trayMenu = EdgeTab.menu(tabCenter: CGPoint(x: 32, y: 120), edge: .left, field: trayRoom, sizes: trayOnly)
check(trayMenu?.variant == .tray, "a short wide room takes the tray")
check(trayMenu != nil && trayMenu!.frame.width <= EdgeTab.trayWidest + 0.001 && EdgeTab.area(trayRoom, tabCenter: CGPoint(x: 32, y: 120)).contains(trayMenu!.frame), "tray width is capped at 310 and inside the area")

// Random menus: inside the area whenever the tab is, and clear of the tab and the keep-outs when one was found.
var menuFound = 0
for _ in 0..<400 {
    let w = CGFloat.random(in: 360...1400, using: &rng), h = CGFloat.random(in: 360...1200, using: &rng)
    let screen = CGSize(width: w, height: h)
    let ins = EdgeTab.Insets(top: Bool.random(using: &rng) ? 59 : 0, left: Bool.random(using: &rng) ? 59 : 0,
                             bottom: Bool.random(using: &rng) ? 34 : 0, right: Bool.random(using: &rng) ? 59 : 0)
    let kb: CGRect? = Bool.random(using: &rng) ? CGRect(x: 0, y: CGFloat.random(in: h * 0.5...h * 0.85, using: &rng), width: w, height: 300) : nil
    let fold: CGRect? = Bool.random(using: &rng) ? EdgeTab.foldBand(screen: screen) : nil
    let keep = EdgeTab.keepOuts(screen: screen, insets: ins, camera: [CGRect(x: w - 80, y: 0, width: 80, height: 84)], island: nil, fold: fold, keyboard: kb)
    let field = EdgeTab.Field(screen: screen, insets: ins, picture: .zero, keepOuts: keep, keyboard: kb)
    let b = EdgeTab.bounds(field)
    let edge = EdgeTab.Edge.allCases.randomElement(using: &rng)!
    let place = EdgeTab.Place(edge: edge, fraction: Double.random(in: 0...1, using: &rng))
    let c = EdgeTab.safeOnEdge(place, in: b, avoiding: keep)
    let size = CGSize(width: CGFloat.random(in: 100...200, using: &rng), height: CGFloat.random(in: 90...190, using: &rng))
    let sizes: [EdgeTab.MenuVariant: CGSize] = [.list: size, .compact: size, .tray: size]
    guard let m = EdgeTab.menu(tabCenter: c, edge: edge, field: field, sizes: sizes) else { continue }
    menuFound += 1
    let a = EdgeTab.area(field, tabCenter: c)
    check(m.frame.minX >= a.minX - 0.001 && m.frame.maxX <= a.maxX + 0.001 && m.frame.minY >= a.minY - 0.001 && m.frame.maxY <= a.maxY + 0.001,
          "a menu is always inside the area: \(screen) ins \(ins) frame \(m.frame) area \(a)")
    check(!a.isEmpty, "the area on the tab's side is not empty")
    let overlapsTab = EdgeTab.overlaps(m.frame, EdgeTab.rect(at: c))
    let overlapsKeep = keep.contains { EdgeTab.overlaps(m.frame, $0) }
    if overlapsTab || overlapsKeep { check(m.frame.width <= 200.01 && m.frame.height <= 190.01, "only a clamped menu may touch the tab or a keep-out") }
}
check(menuFound > 100, "random menus were placed (\(menuFound))")

// MARK: - The Screens panel

let panelSize = CGSize(width: 260, height: 300)
let pTab = CGPoint(x: 919, y: 400)
let pFrame = EdgeTab.panel(field: bigF, size: panelSize, tabCenter: pTab)
check(pFrame.width == 260 && pFrame.height == 300, "the panel takes its measured size up to 260 wide")
check(EdgeTab.area(bigF, tabCenter: pTab).contains(pFrame), "the panel is inside the area on the tab's side of the fold")
check(!bigF.keepOuts.contains { EdgeTab.overlaps(pFrame, $0) }, "centred, it is clear of the camera, fold and home indicator")
check(pFrame.minX >= 495.5 + 7 - 0.001, "the panel stays on the tab's side of the fold (minX \(pFrame.minX))")
let islandPanel = EdgeTab.panel(field: islandField, size: CGSize(width: 260, height: 400))
check(EdgeTab.area(islandField).contains(islandPanel) && !islandField.keepOuts.contains { EdgeTab.overlaps(islandPanel, $0) }, "a panel that would meet the island moves clear of it")
var kbPanelField = islandField
kbPanelField.keyboard = CGRect(x: 0, y: 500, width: 402, height: 374)
kbPanelField.keepOuts = EdgeTab.keepOuts(screen: kbPanelField.screen, insets: kbPanelField.insets, island: CGRect(x: 138, y: 11, width: 126, height: 37), keyboard: kbPanelField.keyboard)
let kbPanel = EdgeTab.panel(field: kbPanelField, size: CGSize(width: 260, height: 300))
check(kbPanel.maxY <= 500 - 7 + 0.001 && kbPanel.minY >= 0, "the panel sits above the keyboard (got \(kbPanel))")
check(kbPanelField.keepOuts.contains { EdgeTab.overlaps(kbPanel, $0) } == false, "and clear of its keep-outs")
var smallPanelField = islandField
smallPanelField.keyboard = CGRect(x: 0, y: 300, width: 402, height: 574)
smallPanelField.keepOuts = EdgeTab.keepOuts(screen: smallPanelField.screen, insets: smallPanelField.insets, island: CGRect(x: 138, y: 11, width: 126, height: 37))
let smallPanel = EdgeTab.panel(field: smallPanelField, size: CGSize(width: 260, height: 900))
check(smallPanel.height <= EdgeTab.area(smallPanelField).height + 0.001 && smallPanel.minY >= EdgeTab.area(smallPanelField).minY - 0.001, "a tall panel is capped at the room above the keyboard")

// MARK: - Screens: the list and the steps

let rows = EdgeTab.screenRows(displays: 3, current: 2, names: ["Built-in Retina Display", "DELL U2723QE", "Virtual Desktop"], virtual: 3)
check(rows.count == 3, "three stops make three rows")
check(rows.map(\.id) == [1, 2, 3] && rows.map(\.isCurrent) == [false, true, false], "the shown stop is marked")
check(rows[0].title == "Built-in Retina Display" && rows[1].title == "DELL U2723QE", "each display is named as the Mac named it")
check(rows[2].isVirtual && rows[2].symbol == "rectangle.dashed" && rows[2].title == "Virtual Desktop" && !rows[0].isVirtual && rows[0].symbol == "desktopcomputer", "the Virtual Desktop is itself")
let noNames = EdgeTab.screenRows(displays: 3, current: 1, names: nil, virtual: nil)
check(noNames.map(\.title) == ["Desktop 1", "Desktop 2", "Desktop 3"], "without names the stops are Desktop 1…n")
let badNames = EdgeTab.screenRows(displays: 2, current: 1, names: ["Only one"], virtual: nil)
check(badNames.map(\.title) == ["Desktop 1", "Desktop 2"], "a names list of another count is not trusted")
let multi = EdgeTab.screens(displays: 3, current: 2, names: ["Built-in Retina Display", "DELL U2723QE", "Virtual Desktop"], virtual: 3, desktopStreams: true)
check(!multi.single && multi.note == nil && multi.rows.count == 3, "several displays are a real list with no note")
let oneStop = EdgeTab.screens(displays: nil, current: nil, names: nil, virtual: nil, desktopStreams: true)
check(oneStop.single && oneStop.note == "This Mac has one display.", "one stop is plainly one display, with the note saying so")
check(oneStop.rows.count == 1 && oneStop.rows[0].id == 0 && oneStop.rows[0].title == "Desktop" && oneStop.rows[0].isCurrent, "one stop lists the Mac's Desktop alone, ticked while the Desktop streams")
let oneStopWindow = EdgeTab.screens(displays: nil, current: nil, names: nil, virtual: nil, desktopStreams: false)
check(oneStopWindow.single && oneStopWindow.rows.count == 1 && !oneStopWindow.rows[0].isCurrent && oneStopWindow.note != nil, "while a window streams the single Desktop row is not ticked (it offers Show)")
let oneListed = EdgeTab.screens(displays: 1, current: 1, names: ["Studio Display"], virtual: nil, desktopStreams: true)
check(oneListed.single && oneListed.rows.count == 1 && oneListed.rows[0].title == "Desktop" && oneListed.note != nil, "a Mac with one display says so and lists one Desktop")
let badCurrent = EdgeTab.screens(displays: 2, current: 5, names: nil, virtual: nil, desktopStreams: true)
check(badCurrent.single && badCurrent.rows.count == 1, "a current stop out of range falls back to the single Desktop with its note")
let virtualByName = EdgeTab.screenRows(displays: 2, current: 1, names: ["A", "Virtual Desktop"], virtual: 2)
check(virtualByName[1].isVirtual && virtualByName[1].title == "Virtual Desktop", "the virtual stop named by the Mac is the Virtual Desktop row")
check(EdgeTab.retarget(name: "LG HDR 4K", names: ["Built-in Retina Display", "LG HDR 4K"], count: 2) == 2, "the stop tapped is followed by name when another display goes")
check(EdgeTab.retarget(name: "DELL U2723QE", names: ["Built-in Retina Display", "LG HDR 4K"], count: 2) == nil, "a stop that went has no new place")
check(EdgeTab.retarget(name: nil, names: ["A", "B"], count: 2) == nil && EdgeTab.retarget(name: "A", names: nil, count: 2) == nil, "without names a changed list has no target to follow")
check(EdgeTab.retarget(name: "A", names: ["A", "B"], count: 3) == nil && EdgeTab.retarget(name: "A", names: ["A", "B"], count: 0) == nil, "a list of another count or none is not trusted")
check(EdgeTab.retarget(name: " B ", names: ["A", "B"], count: 2) == 2, "names are compared trimmed")

func stepsD(_ steps: [EdgeTab.DisplayStep]) -> String {
    steps.map { switch $0 { case .showDesktop: return "D"; case .next: return "N"; case .virtualDesktop: return "V" } }.joined()
}
check(stepsD(EdgeTab.displaySteps(current: 2, target: 2, count: 3, virtual: nil, byName: false, desktopStreams: true)).isEmpty, "tapping the stop shown does nothing")
check(stepsD(EdgeTab.displaySteps(current: 2, target: 2, count: 3, virtual: nil, byName: false, desktopStreams: false)) == "D", "from a window, the stop shown asks for the Desktop")
check(stepsD(EdgeTab.displaySteps(current: 1, target: 2, count: 3, virtual: nil, byName: false, desktopStreams: true)) == "N", "one step forward to the next stop")
check(stepsD(EdgeTab.displaySteps(current: 3, target: 1, count: 3, virtual: nil, byName: false, desktopStreams: true)) == "N", "it wraps round the last stop to the first in one step")
check(stepsD(EdgeTab.displaySteps(current: 1, target: 3, count: 3, virtual: nil, byName: false, desktopStreams: false)) == "DNN", "from a window it brings the Desktop up, then steps")
check(stepsD(EdgeTab.displaySteps(current: 1, target: 4, count: 4, virtual: 4, byName: true, desktopStreams: true)) == "V", "the Virtual Desktop by name in one ask")
check(stepsD(EdgeTab.displaySteps(current: 2, target: 4, count: 4, virtual: 4, byName: true, desktopStreams: false)) == "V", "by name from a window too")
check(stepsD(EdgeTab.displaySteps(current: 2, target: 4, count: 4, virtual: 4, byName: false, desktopStreams: true)) == "NN", "an older Mac steps to it")
check(stepsD(EdgeTab.displaySteps(current: 1, target: 4, count: 4, virtual: 4, byName: false, desktopStreams: false)) == "DNNN", "from a window on an older Mac, Desktop then steps")
check(stepsD(EdgeTab.displaySteps(current: 4, target: 4, count: 4, virtual: 4, byName: true, desktopStreams: true)) == "V", "asking for the Virtual Desktop while on it is harmless (the host does nothing)")
check(stepsD(EdgeTab.displaySteps(current: nil, target: 2, count: 3, virtual: nil, byName: false, desktopStreams: true)) == "", "an unknown stop does not guess a number of steps")
check(stepsD(EdgeTab.displaySteps(current: nil, target: 2, count: 3, virtual: nil, byName: false, desktopStreams: false)) == "D", "an unknown stop only brings the Desktop up")
check(EdgeTab.displaySteps(current: 1, target: 0, count: 3, virtual: nil, byName: false, desktopStreams: true).isEmpty, "the single Desktop row (id 0) steps nowhere")
check(EdgeTab.displaySteps(current: 2, target: 5, count: 3, virtual: nil, byName: false, desktopStreams: true).isEmpty, "a target past the stops steps nowhere")
check(EdgeTab.displaySteps(current: 1, target: 1, count: 1, virtual: nil, byName: false, desktopStreams: true).isEmpty, "one stop, nowhere to go")
for _ in 0..<500 {
    let count = Int.random(in: 2...9, using: &rng), current = Int.random(in: 1...count, using: &rng), target = Int.random(in: 1...count, using: &rng)
    let virtual = Bool.random(using: &rng) ? Int.random(in: 1...count, using: &rng) : nil
    let byName = Bool.random(using: &rng), desktop = Bool.random(using: &rng)
    let steps = EdgeTab.displaySteps(current: current, target: target, count: count, virtual: virtual, byName: byName, desktopStreams: desktop)
    if byName, let virtual, target == virtual {
        check(steps == [.virtualDesktop], "by-name virtual is one ask")
    } else {
        let nexts = steps.filter { $0 == .next }.count
        check(nexts == (target - current + count) % count, "the number of next steps is the forward distance")
        check(steps.contains(.showDesktop) == !desktop, "the Desktop is picked first exactly when a window streams")
        check(!steps.contains(.showDesktop) || steps.first == .showDesktop, "the Desktop pick, if any, comes first")
        if desktop && target == current { check(steps.isEmpty, "same stop and Desktop streams: nothing") }
    }
}

// MARK: - The summary

if failures == 0 {
    print("edge-tab: all \(checks) checks passed")
} else {
    print("edge-tab: \(failures) of \(checks) checks FAILED")
    exit(1)
}