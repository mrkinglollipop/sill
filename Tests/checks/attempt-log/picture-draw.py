"""Picture Smoothing's retained renderer must report a new draw after session clear."""
from pathlib import Path

app = Path(__file__).resolve().parents[3] / "iOSClient"
metal = (app / "MetalStreamRenderer.swift").read_text()
display = (app / "HEVCDisplayView.swift").read_text()


def section(text, start, end):
    at = text.find(start)
    return text[at:].split(end, 1)[0] if at >= 0 else ""


clear = section(metal, "func clear()", "/// One frame")
draw_pending = section(metal, "private func drawPending()", "/// Black")
draw = section(metal, "private func draw(_ image", "/// How long")
completed = section(metal, "private func reportFirstDraw(", "///")
show = section(display, "func showRenderer(", "/// A renderer")
display_clear = section(display, "func clear()", "///")
checks = {
    "a retained renderer rearms its next real draw on session clear":
        "firstDrawOwed = true" in clear and "ownRenderer?.clear()" in display_clear
        and 'self.onPictureDrawn?("metal")' in show,
    "a pending draw from the old session cannot consume or fire the new first-draw witness":
        "firstDrawGeneration += 1" in clear
        and "let drawGeneration = firstDrawGeneration" in draw_pending
        and "drawGeneration == firstDrawGeneration" in draw
        and "drawGeneration == firstDrawGeneration" in completed,
    "the witness waits for a successful GPU completion":
        "buffer.status == .completed" in draw and "reportFirstDraw(drawGeneration)" in draw,
}
for name, ok in checks.items():
    print(f"{'ok' if ok else 'FAIL'} {name}")
raise SystemExit(0 if all(checks.values()) else 1)
