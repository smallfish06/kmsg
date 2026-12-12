"""Execute production chat-row classification for Unicode/keycap/numeric titles.

Regression for talkfriend 2026-12-12: a user whose KakaoTalk profile name was
"2️⃣" failed 13 consecutive code connections across two bridges as
`(Unknown Chat)` (`chat_83b5774673bf`). Swift's `Character.isNumber` returned
true for keycap emoji ("2️⃣"), circled numerals ("①"), Roman numerals ("Ⅱ"),
and CJK numeral characters ("一", "二"), so `isUnreadCountLike` rejected those
names as unread badges. Pure ASCII-digit names ("2", "0216", "1004") also
collapsed to `(Unknown Chat)` and were misread as unread counts.

Compiles the production normalizer and row classification methods verbatim from
ChatListScanner.swift without Accessibility or KakaoTalk.
"""

import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

from test_auth_ack_structure_scope import block, swiftc_command


ROOT = Path(__file__).resolve().parents[1]
SCANNER = ROOT / "Sources/kmsg/KakaoTalk/ChatListScanner.swift"
UNKNOWN_CHAT_ID = "chat_" + hashlib.sha256(b"unknownchat").hexdigest()[:12]


def production_block(source, signature):
    return block(source, source.index(signature))


def program(source):
    normalizer = production_block(source, "enum ChatTextNormalizer {")
    members = "\n\n".join(production_block(source, signature) for signature in (
        "private struct RowTextNode {",
        "private struct RowContent {",
        "private func extractTitle(from",
        "private func extractTitleCandidate(from",
        "private func extractPreview(from",
        "private func extractUnread(from",
        "private func titleCandidate(",
        "private func previewCandidate(",
        "private func normalizedText(",
    ))
    return STUBS + normalizer + "\nstruct ScannerFixture {\n" + members + ADAPTER


STUBS = r'''
import Foundation
let kAXStaticTextRole = "AXStaticText", kAXTextAreaRole = "AXTextArea"
let kAXRowRole = "AXRow", kAXCellRole = "AXCell", kAXGroupRole = "AXGroup"
let kAXListRole = "AXList", kAXTableRole = "AXTable", kAXOutlineRole = "AXOutline"
struct ChatListTitleObservation {}
struct Fixture: Decodable {
    let name: String?
    let clock: String?
    let preview: String?
    let badge: String?
    let countLabel: Bool
    let clockFirst: Bool
    let rowTitle: String?
    let nameAsRowTitle: Bool
}
struct Observation: Encodable {
    let title: String
    let preview: String?
    let unread: Int?
    let nameIsUnreadLike: Bool?
    let badgeIsUnreadLike: Bool?
    let normalizedMatch: String
}
'''


ADAPTER = r'''
    func observe(_ fixture: Fixture) -> Observation {
        var nodes: [RowTextNode] = []
        let clockNode = fixture.clock.map {
            RowTextNode(role: kAXStaticTextRole, value: $0, title: nil, identifier: nil)
        }
        if fixture.clockFirst, let clockNode { nodes.append(clockNode) }
        if let name = fixture.name, !fixture.nameAsRowTitle {
            nodes.append(RowTextNode(role: kAXStaticTextRole, value: name, title: nil, identifier: nil))
        }
        if let badge = fixture.badge {
            nodes.append(RowTextNode(
                role: kAXStaticTextRole, value: badge, title: nil,
                identifier: fixture.countLabel ? "Count Label" : nil
            ))
        }
        if !fixture.clockFirst, let clockNode { nodes.append(clockNode) }
        if let preview = fixture.preview {
            nodes.append(RowTextNode(role: kAXTextAreaRole, value: preview, title: nil, identifier: nil))
        }
        let sawClock = fixture.clock.map(ChatTextNormalizer.isClockLikeValue) ?? false
        let effectiveRowTitle = fixture.nameAsRowTitle ? fixture.name : fixture.rowTitle
        let content = RowContent(
            rowRole: kAXRowRole, rowValue: nil,
            rowTitle: effectiveRowTitle, rowIdentifier: nil,
            textNodes: nodes, sawClockText: sawClock, nodesVisited: nodes.count + 1,
            titleObservation: ChatListTitleObservation()
        )
        let title = extractTitle(from: content)
        return Observation(
            title: title,
            preview: extractPreview(from: content, title: title),
            unread: extractUnread(from: content),
            nameIsUnreadLike: fixture.name.map(ChatTextNormalizer.isUnreadCountLike),
            badgeIsUnreadLike: fixture.badge.map(ChatTextNormalizer.isUnreadCountLike),
            normalizedMatch: ChatTextNormalizer.normalizeForMatch(title)
        )
    }
}
let input = FileHandle.standardInput.readDataToEndOfFile()
let fixtures = try JSONDecoder().decode([Fixture].self, from: input)
let observations = fixtures.map { ScannerFixture().observe($0) }
print(String(decoding: try JSONEncoder().encode(observations), as: UTF8.self))
'''


def fixture(
    name,
    clock="오후 5:05",
    preview="536828",
    badge="1",
    count_label=True,
    clock_first=False,
    row_title=None,
    name_as_row_title=False,
):
    return dict(
        name=name,
        clock=clock,
        preview=preview,
        badge=badge,
        countLabel=count_label,
        clockFirst=clock_first,
        rowTitle=row_title,
        nameAsRowTitle=name_as_row_title,
    )


@unittest.skipIf(shutil.which("swiftc") is None, "swiftc unavailable")
class ChatTitleNumericAndEmojiTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory(prefix="kmsg-title-numeric-emoji-")
        cls.addClassCleanup(cls.temp.cleanup)
        main = Path(cls.temp.name) / "main.swift"
        main.write_text(program(SCANNER.read_text(encoding="utf-8")), encoding="utf-8")
        cls.binary = Path(cls.temp.name) / "title-numeric-check"
        built = subprocess.run(
            [*swiftc_command(), str(main), "-o", str(cls.binary)],
            capture_output=True,
            text=True,
        )
        if built.returncode:
            raise AssertionError(built.stderr)

    def observe(self, fixtures):
        result = subprocess.run(
            [str(self.binary)],
            input=json.dumps(fixtures, ensure_ascii=False),
            capture_output=True,
            text=True,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout)

    def test_keycap_unicode_numeral_and_symbol_names_remain_titles(self):
        names = [
            "2️⃣", "1️⃣", "0️⃣", "9️⃣", "2️⃣2️⃣",
            "①", "②", "⑩", "❶", "⑴", "⒈",
            "Ⅰ", "Ⅱ", "Ⅲ",
            "一", "二", "三", "十", "百", "千", "万", "零",
            "½", "²", "₃", "０", "２", "１２３",
            "+", ",", "+++", ",,,", "+1", "1++", "1,2",
        ]
        for name_as_row_title in (False, True):
            for clock_first in (False, True):
                for badge, expected_unread in (("1", 1), (None, None)):
                    rows = [
                        fixture(
                            name,
                            badge=badge,
                            clock_first=clock_first,
                            name_as_row_title=name_as_row_title,
                        )
                        for name in names
                    ]
                    for name, result in zip(names, self.observe(rows)):
                        with self.subTest(
                            name=name,
                            row_title=name_as_row_title,
                            clock_first=clock_first,
                            badge=badge,
                        ):
                            self.assertFalse(result["nameIsUnreadLike"], result)
                            self.assertEqual(result["title"], name)
                            self.assertEqual(result.get("preview"), "536828")
                            self.assertEqual(result.get("unread"), expected_unread)
                            chat_id = "chat_" + hashlib.sha256(
                                result["normalizedMatch"].encode("utf-8")
                            ).hexdigest()[:12]
                            self.assertNotEqual(chat_id, UNKNOWN_CHAT_ID)

    def test_ascii_numeric_names_survive_on_clock_bearing_rows(self):
        names = ["0", "2", "7", "99", "0216", "1004", "12345"]
        for name_as_row_title in (False, True):
            for clock_first in (False, True):
                unread_rows = [
                    fixture(
                        name,
                        badge="1",
                        clock_first=clock_first,
                        name_as_row_title=name_as_row_title,
                    )
                    for name in names
                ]
                for name, result in zip(names, self.observe(unread_rows)):
                    with self.subTest(
                        mode="unread",
                        name=name,
                        row_title=name_as_row_title,
                        clock_first=clock_first,
                    ):
                        self.assertEqual(result["title"], name)
                        self.assertEqual(result.get("preview"), "536828")
                        self.assertEqual(result.get("unread"), 1)

                read_rows = [
                    fixture(
                        name,
                        preview="안녕하세요",
                        badge=None,
                        clock_first=clock_first,
                        name_as_row_title=name_as_row_title,
                    )
                    for name in names
                ]
                for name, result in zip(names, self.observe(read_rows)):
                    with self.subTest(
                        mode="read",
                        name=name,
                        row_title=name_as_row_title,
                        clock_first=clock_first,
                    ):
                        self.assertEqual(result["title"], name)
                        self.assertEqual(result.get("preview"), "안녕하세요")
                        self.assertIsNone(result.get("unread"))

                unlabeled_badge_rows = [
                    fixture(
                        name,
                        badge="3",
                        count_label=False,
                        clock_first=clock_first,
                        name_as_row_title=name_as_row_title,
                    )
                    for name in names
                ]
                for name, result in zip(names, self.observe(unlabeled_badge_rows)):
                    with self.subTest(
                        mode="unlabeled-badge",
                        name=name,
                        row_title=name_as_row_title,
                        clock_first=clock_first,
                    ):
                        self.assertEqual(result["title"], name)
                        self.assertEqual(result.get("unread"), 3)

    def test_valid_ascii_unread_badges_still_detected(self):
        cases = [
            ("1", 1),
            ("2", 2),
            ("99", 99),
            ("300+", 300),
            ("999+", 999),
            ("1,000", 1000),
            ("1,000+", 1000),
        ]
        # Missing title with Count Label badge still resolves as (Unknown Chat) + badge count.
        missing_rows = [fixture(None, badge=raw) for raw, _ in cases]
        for (raw, expected), result in zip(cases, self.observe(missing_rows)):
            with self.subTest(mode="missing-title", badge=raw):
                self.assertTrue(result["badgeIsUnreadLike"])
                self.assertEqual(result["title"], "(Unknown Chat)")
                self.assertEqual(result.get("unread"), expected)

        # Normal title with unlabeled badge still reports the unread count.
        unlabeled_rows = [
            fixture("홍길동", badge=raw, count_label=False) for raw, _ in cases
        ]
        for (raw, expected), result in zip(cases, self.observe(unlabeled_rows)):
            with self.subTest(mode="unlabeled-normal", badge=raw):
                self.assertEqual(result["title"], "홍길동")
                self.assertEqual(result.get("unread"), expected)

    def test_unlabeled_numeric_row_without_clock_remains_unknown(self):
        rows = [
            fixture("12345", clock=None, preview=None, badge=None, count_label=False),
            fixture("123", clock=None, preview=None, badge="123", count_label=False),
        ]
        results = self.observe(rows)
        self.assertEqual(results[0]["title"], "(Unknown Chat)")
        self.assertEqual(results[0].get("unread"), 12345)
        self.assertEqual(results[1]["title"], "(Unknown Chat)")
        self.assertEqual(results[1].get("unread"), 123)

    def test_clock_row_title_does_not_suppress_numeric_child_title_or_unread(self):
        rows = [
            fixture("0216", clock="오후 5:05", preview="안녕", badge=None, row_title="오후 8:45"),
            fixture("0216", clock="오후 5:05", preview="536828", badge="1", count_label=False, row_title="오후 8:45"),
        ]
        results = self.observe(rows)
        self.assertEqual(results[0]["title"], "0216")
        self.assertIsNone(results[0].get("unread"))
        self.assertEqual(results[1]["title"], "0216")
        self.assertEqual(results[1].get("unread"), 1)


if __name__ == "__main__":
    unittest.main()
