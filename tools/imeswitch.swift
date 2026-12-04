import Carbon
import Foundation

func sources() -> [(String, String, TISInputSource)] {
    var out: [(String, String, TISInputSource)] = []
    guard let list = TISCreateInputSourceList(nil, true)?.takeRetainedValue() as? [TISInputSource] else { return out }
    for s in list {
        func str(_ key: CFString) -> String {
            guard let p = TISGetInputSourceProperty(s, key) else { return "" }
            return Unmanaged<CFString>.fromOpaque(p).takeUnretainedValue() as String
        }
        out.append((str(kTISPropertyInputSourceID), str(kTISPropertyLocalizedName), s))
    }
    return out
}

let all = sources()
for (id, name, _) in all where id.contains("SCIM") || id.contains("ABC") || id.contains("inputmethod") {
    print("source:", id, "|", name)
}
let args = CommandLine.arguments
if args.count > 1 {
    let want = args[1]
    for (id, name, s) in all where id == want || name == want {
        let r = TISSelectInputSource(s)
        print("select", id, "->", r)
        exit(0)
    }
    print("not found:", want)
}
