#!/usr/bin/env python3
"""Writes TriggerIOFix.kext's Info.plist: the Trigger I/O's own USB description with legal packet sizes."""
import pathlib
import plistlib

ORIGINAL = bytes.fromhex(
    "09025200020100a082" "090400000001010000" "092401000109000101" "090401000201030003"
    "07240100012e00" "062402010104" "092403010201010105"
    "07058102040000" "0525010102" "07050102040000" "0525010101")
assert len(ORIGINAL) == 82 == int.from_bytes(ORIGINAL[2:4], "little")

fixed = bytearray(ORIGINAL)
for endpoint in ("07058102040000", "07050102040000"):
    at = ORIGINAL.index(bytes.fromhex(endpoint))
    fixed[at + 4] = 8       # wMaxPacketSize: 4 is illegal for bulk, 8 is the smallest legal size
assert sum(a != b for a, b in zip(ORIGINAL, fixed)) == 2

MERGE = "com.apple.driver.AppleUSBHostMergeProperties"
info = {
    "CFBundleDevelopmentRegion": "English",
    "CFBundleIdentifier": "com.umilan.TriggerIOFix",
    "CFBundleInfoDictionaryVersion": "6.0",
    "CFBundleName": "Trigger IO Fix",
    "CFBundlePackageType": "KEXT",
    "CFBundleShortVersionString": "1.0",
    "CFBundleVersion": "1.0",
    "IOKitPersonalities": {"Alesis Trigger IO descriptor override": {
        "CFBundleIdentifier": MERGE,
        "IOClass": "AppleUSBHostMergeProperties",
        "IOProviderClass": "IOUSBHostDevice",
        "idVendor": 0x13B2,
        "idProduct": 0x0021,
        "IOProviderMergeProperties": {"kUSBDescriptorOverride": {
            "descriptor": bytes(fixed), "index": 0, "languageID": 0}},
    }},
    "OSBundleLibraries": {MERGE: "1.0"},
    "OSBundleRequired": "Root",
}
out = pathlib.Path(__file__).parent / "TriggerIOFix.kext/Contents/Info.plist"
out.write_bytes(plistlib.dumps(info))
