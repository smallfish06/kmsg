"""Regression tests for photo/file attachment rows in TranscriptReader.

Photos/bundles with save buttons and file attachments (metadata + save button)
must never be dropped as system rows when includeSystemMessages is false.
"""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from test_read_text_background import production_harness

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = ROOT / "tests/fixtures/read_text_background.swift"

CASES = r'''
func check(_ label: String, _ condition: Bool) { if !condition { fatalError("FAIL: \(label)") } }
let parser = Parser()
let root = UIElement(kAXScrollAreaRole, CGRect(x: 769, y: 323, width: 382, height: 434))
let reference = Date(timeIntervalSince1970: 1_790_773_000)

func makeRow(_ children: [UIElement], y: CGFloat = 405, height: CGFloat = 120) -> UIElement {
    UIElement(kAXRowRole, CGRect(x: 770, y: y, width: 380, height: height), children: [
        UIElement(kAXCellRole, CGRect(x: 770, y: y, width: 380, height: height), children: children)
    ])
}

func button(_ title: String, frame: CGRect? = nil) -> UIElement {
    let b = UIElement(kAXButtonRole, frame)
    b.title = title
    return b
}

func parse(_ rows: [UIElement]) -> [TranscriptMessage] {
    parser.parseMessages(
        from: rows,
        transcriptRoot: root,
        limit: 20,
        includeSystemMessages: false,
        referenceDate: reference,
        frameCache: FrameCache()
    )
}

// 1. Peer photo / bundled photo row with a "저장" button must NOT be dropped as system row.
let peerName = UIElement(kAXStaticTextRole, CGRect(x: 820, y: 385, width: 48, height: 16), "유란")
let photo1 = UIElement(kAXImageRole, CGRect(x: 820, y: 405, width: 120, height: 120))
let photo2 = UIElement(kAXImageRole, CGRect(x: 944, y: 405, width: 120, height: 120))
let saveBtn = button("저장", frame: CGRect(x: 820, y: 530, width: 50, height: 22))
let photoTime = UIElement(kAXStaticTextRole, CGRect(x: 1070, y: 510, width: 48, height: 14), "오후 3:42")
let bundledPhotoRow = makeRow([peerName, photo1, photo2, saveBtn, photoTime], y: 380, height: 180)
let bundledResult = parse([bundledPhotoRow])
check("photo bundle with save button emitted", bundledResult.count == 1)
check("photo bundle body is [사진]", bundledResult[0].body == "[사진]")
check("photo bundle keeps both image frames", bundledResult[0].imageCount == 2 && bundledResult[0].imageFrames.count == 2)
check("photo bundle keeps peer author", bundledResult[0].author == "유란")

// 1b. Outgoing (right-side) photo bundle must still resolve as (me) using the union frame.
let rightPhoto1 = UIElement(kAXImageRole, CGRect(x: 888, y: 405, width: 120, height: 120))
let rightPhoto2 = UIElement(kAXImageRole, CGRect(x: 1012, y: 405, width: 120, height: 120))
let outgoingBundleRow = makeRow([rightPhoto1, rightPhoto2, button("저장", frame: CGRect(x: 1080, y: 530, width: 50, height: 22))], y: 380, height: 180)
let outgoingBundleResult = parse([bundledPhotoRow, outgoingBundleRow])
check("outgoing photo bundle emitted as (me)", outgoingBundleResult.count == 2 && outgoingBundleResult[1].author == nil && outgoingBundleResult[1].authorSource == "default-me")

// 2. Peer image-file attachment row with filename text area + expiry/size + save buttons.
let imgFileRow = makeRow([
    UIElement(kAXStaticTextRole, CGRect(x: 820, y: 385, width: 48, height: 16), "유란"),
    UIElement(kAXTextAreaRole, CGRect(x: 825, y: 408, width: 140, height: 20), "screenshot.png"),
    UIElement(kAXStaticTextRole, CGRect(x: 825, y: 432, width: 140, height: 16), "유효기간 ~2026.12.31"),
    UIElement(kAXStaticTextRole, CGRect(x: 825, y: 450, width: 100, height: 16), "용량 1.2 MB"),
    button("저장", frame: CGRect(x: 825, y: 470, width: 48, height: 22)),
    button("다른 이름으로 저장", frame: CGRect(x: 878, y: 470, width: 96, height: 22)),
    UIElement(kAXStaticTextRole, CGRect(x: 990, y: 474, width: 48, height: 14), "오후 3:43")
])
let imgFileResult = parse([imgFileRow])
check("file row with body + metadata + actions emitted", imgFileResult.count == 1)
check("file row keeps filename body", imgFileResult[0].body == "screenshot.png")
check("file row keeps hasAttachment", imgFileResult[0].hasAttachment && imgFileResult[0].attachmentCount >= 3)
check("file row keeps peer author", imgFileResult[0].author == "유란")

// 3. File attachment row with NO AXTextArea (filename/size/save button only) synthesizes [파일].
let bodylessLeftFile = makeRow([
    UIElement(kAXStaticTextRole, CGRect(x: 820, y: 385, width: 48, height: 16), "유란"),
    UIElement(kAXStaticTextRole, CGRect(x: 825, y: 408, width: 140, height: 16), "photo_01.jpg"),
    UIElement(kAXStaticTextRole, CGRect(x: 825, y: 428, width: 120, height: 16), "용량 850 KB"),
    button("저장", frame: CGRect(x: 825, y: 450, width: 48, height: 22)),
    UIElement(kAXStaticTextRole, CGRect(x: 980, y: 454, width: 48, height: 14), "오후 3:44")
])
let leftFileResult = parse([bodylessLeftFile])
check("bodyless peer file row emitted", leftFileResult.count == 1)
check("bodyless peer file row synthesizes [파일]", leftFileResult[0].body == "[파일]")
check("bodyless peer file row keeps peer author", leftFileResult[0].author == "유란")
check("bodyless peer file row keeps hasAttachment", leftFileResult[0].hasAttachment)

// 4. Right-side (outgoing) bodyless file row must resolve as (me), NOT peer.
let bodylessRightFile = makeRow([
    UIElement(kAXStaticTextRole, CGRect(x: 980, y: 408, width: 140, height: 16), "reply_doc.pdf"),
    button("저장", frame: CGRect(x: 1060, y: 440, width: 48, height: 22)),
    UIElement(kAXStaticTextRole, CGRect(x: 920, y: 444, width: 48, height: 14), "오후 3:45")
])
let rightFileResult = parse([bodylessLeftFile, bodylessRightFile])
check("outgoing bodyless file row emitted", rightFileResult.count == 2)
check("outgoing bodyless file row attributed to (me)", rightFileResult[1].author == nil && rightFileResult[1].authorSource == "default-me")

// 5. Unmeasured bodyless file row (no element frames) stays unattributed instead of guessing left from full rowFrame.
let unmeasuredFile = makeRow([
    UIElement(kAXStaticTextRole, nil, "offscreen.png"),
    button("저장", frame: nil)
])
let unmeasuredResult = parse([bodylessLeftFile, unmeasuredFile])
check("unmeasured bodyless file row stays unattributed", unmeasuredResult.count == 2 && unmeasuredResult[1].author == nil && unmeasuredResult[1].authorSource == "unattributed")

// 6. Bare "·" delimiter row without body/images/strong attachment still filtered as system row.
let bareDelimiterRow = makeRow([UIElement(kAXStaticTextRole, CGRect(x: 940, y: 410, width: 8, height: 16), "·")])
check("bare delimiter row remains filtered", parse([bareDelimiterRow]).isEmpty)

// 7. System date separator still filtered and resets left anchor.
let dateRow = makeRow([UIElement(kAXTextAreaRole, CGRect(x: 880, y: 410, width: 160, height: 20), "12월 17일 목요일")])
let followUpText = makeRow([UIElement(kAXTextAreaRole, CGRect(x: 825, y: 450, width: 120, height: 20), "보여욤??")])
let dateAndFollowUp = parse([bodylessLeftFile, dateRow, followUpText])
check("date separator still filtered", dateAndFollowUp.count == 2)
check("date separator still resets left anchor", dateAndFollowUp[1].author == nil && dateAndFollowUp[1].authorSource == "left-unresolved")

print("OK: photo bundle and file attachment row preservation verified")
'''


@unittest.skipIf(shutil.which("swiftc") is None, "swiftc not available")
class ReadAttachmentRowsTests(unittest.TestCase):
    def test_attachment_and_photo_bundle_rows_preserved(self):
        harness = production_harness()
        # Strip the default read_text_background cases and attach our cases.
        source_prefix = harness.split("func check(", 1)[0]
        program = source_prefix + CASES
        with tempfile.TemporaryDirectory() as tmp:
            main = Path(tmp) / "main.swift"
            main.write_text(program)
            binary = Path(tmp) / "attachment_check"
            args = []
            if sys.platform == "darwin" and not os.environ.get("SDKROOT"):
                sdk = subprocess.run(["xcrun", "--sdk", "macosx", "--show-sdk-path"], capture_output=True, text=True)
                if sdk.returncode == 0:
                    args = ["-sdk", sdk.stdout.strip()]
            helpers = [
                ROOT / f"Sources/kmsg/KakaoTalk/{name}.swift"
                for name in [
                    "TranscriptAuthorEvidence",
                    "TranscriptRightEdgeAlignment",
                    "TranscriptNativeObservation",
                    "TranscriptReadEvidenceDiagnostics",
                ]
            ]
            build = subprocess.run(
                ["swiftc", *args, *map(str, helpers), str(main), "-o", str(binary)],
                capture_output=True,
                text=True,
            )
            self.assertEqual(build.returncode, 0, build.stderr)
            run = subprocess.run([str(binary)], capture_output=True, text=True)
            self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
            self.assertIn("OK:", run.stdout)


if __name__ == "__main__":
    unittest.main()
