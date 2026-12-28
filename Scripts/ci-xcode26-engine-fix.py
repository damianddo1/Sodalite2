"""Cloud builds only. Xcode 26 cannot type-check one expression in AetherEngine's diagnostics
(PerFrameBenchmark.keyFramePacket); Xcode 27 can. Splits it into typed steps with the same result.
Usage: ci-xcode26-engine-fix.py <SourcePackages dir>"""
import os, pathlib, sys

path = pathlib.Path(sys.argv[1]) / "checkouts/AetherEngine/Sources/AetherEngine/Diagnostics/PerFrameBenchmark.swift"
old = """        let nals: [[UInt8]] = [[35 << 1, 1, 0x50], sei]
            + (0 ..< 4).map { i in [19 << 1, 1] + (0 ..< sliceBytes / 4).map { UInt8(0x11 &+ UInt8(truncatingIfNeeded: $0 &* 7 &+ i)) | 1 } }
        return nals.flatMap { nal in
            [UInt8(nal.count >> 24 & 0xFF), UInt8(nal.count >> 16 & 0xFF), UInt8(nal.count >> 8 & 0xFF),
             UInt8(nal.count & 0xFF)] + nal
        }
"""
new = """        var nals: [[UInt8]] = [[35 << 1, 1, 0x50], sei]
        for i in 0 ..< 4 {
            var slice: [UInt8] = [19 << 1, 1]
            for n in 0 ..< sliceBytes / 4 {
                let mixed: Int = n &* 7 &+ i
                let low = UInt8(truncatingIfNeeded: mixed)
                let value: UInt8 = 0x11 &+ low
                slice.append(value | 1)
            }
            nals.append(slice)
        }
        var packet: [UInt8] = []
        for nal in nals {
            let count: Int = nal.count
            packet.append(UInt8(truncatingIfNeeded: count >> 24))
            packet.append(UInt8(truncatingIfNeeded: count >> 16))
            packet.append(UInt8(truncatingIfNeeded: count >> 8))
            packet.append(UInt8(truncatingIfNeeded: count))
            packet.append(contentsOf: nal)
        }
        return packet
"""
text = path.read_text()
if text.count(old) != 1:
    sys.exit("The engine source changed; this fix may no longer be needed.")
os.chmod(path, 0o644)
path.write_text(text.replace(old, new))
print("Split the expression Xcode 26 cannot type-check.")
