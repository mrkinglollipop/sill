"""Put the production methods into the fixture's identically shaped types, with an inert SCStream and no real UI."""
import pathlib
import sys

root = pathlib.Path(sys.argv[1])
here = pathlib.Path(__file__).resolve().parent

def host(name):
    return (root / "Sources" / "SillHost" / (name + ".swift")).read_text()

def functions(source, *names):
    lines = source.splitlines()
    for name in names:
        i = next((i for i, line in enumerate(lines) if line.startswith("    ") and f"func {name}(" in line), None)
        if i is None:
            continue   # removed method in one of the revisions under test
        end = next(j for j in range(i + 1, len(lines)) if lines[j] == "    }")
        yield "\n".join(lines[i:end + 1]).replace("    private func ", "    func ").replace("    package func ", "    func ")

coordinator = host("StreamCoordinator")
capture = host("WindowCapture")
catalog = host("WindowCatalog")
own = host("OwnApp")
fixture = (here / "fixture.swift").read_text()
print(fixture
      .replace("// CAPTURE PRODUCTION", "\n".join(functions(capture, "updateFilter")))
      .replace("// CATALOG PRODUCTION", "\n".join(functions(catalog, "resolveOwnApplication", "rememberOwnApplication")))
      .replace("// CATALOG APPLICATION", next(line.strip() for line in catalog.splitlines()
                                               if "content.applications.first { $0.processID == Self.ownPID }" in line
                                               or line.strip() == "rememberOwnApplication(in: content)"))
      .replace("// OWN PRODUCTION", "\n".join(functions(own, "desktopFilter")))
      .replace("// COORDINATOR PRODUCTION", "\n".join(functions(coordinator, "desktopFilterNow", "desktopCapture",
          "curtainWindowsChanged", "updateDesktopFilterForCurtain", "retryDesktopAfterCurtainLookup", "retryDesktopWhenAvailable", "desktopStreamForCurtain",
          "showFilesPick", "settleSwitch", "waitForSwitch"))))