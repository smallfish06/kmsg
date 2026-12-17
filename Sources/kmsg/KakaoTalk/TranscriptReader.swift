import ApplicationServices.HIServices
import Foundation

struct TranscriptMessage: Encodable, Equatable, Sendable {
    let author: String?
    let timeRaw: String?
    let body: String
    let imageCount: Int
    let linkCount: Int
    let attachmentCount: Int
    let isSystem: Bool
    /// How `author` was decided ("explicit"/"default-me"/"left-chain"/
    /// "left-unresolved"/"left-time-guard"/"unattributed"/...). "unattributed"
    /// means the side judgment failed (missing bounds, ambiguous geometry,
    /// or an unmeasured link) — author nil there is NOT a "(me)" verdict, and
    /// consumers must not anchor or gate on such rows (talkfriend 2026-08-14).
    let authorSource: String?
    /// Internal diagnostic only; no message content or new JSON field.
    let authorUnresolvedReason: String?
    /// Internal count-only provenance for measured same-snapshot alignment.
    let authorRightAligned: Bool
    /// How `timeRaw` was decided. "explicit" = this row carries its own time
    /// label; "group-tail" = inherited from the next stamped row on the same
    /// side (KakaoTalk labels only the LAST bubble of a same-minute run, so
    /// the earlier bubbles of a burst have no label of their own);
    /// "tail-unknown" = inherited from the nearest later labelled row whose
    /// side could not be measured (second choice); "prev-side"
    /// / "prev-any" = the old backward guess from an earlier row, kept only as
    /// a last resort — it is what stamped a burst's leading bubbles with the
    /// previous sender's minute (talkfriend 2026-08-14~21: 66% of ">5min late"
    /// rows carried the minute of our own last reply, and the same bubble got
    /// two different minutes across reads, defeating the server's
    /// (body, minute) replay dedup). nil when no time could be resolved.
    let timeSource: String?
    let logicalTimestamp: Date?
    /// Calendar date of the message ("YYYY-MM-DD"), read from the time
    /// label's AXHelp tooltip. nil when the tooltip was unavailable.
    let date: String?
    /// AX screen-space frames for the message images that survived the
    /// transcript reader's avatar/icon filtering. These are intentionally not
    /// encoded; `read --capture-images` uses them to crop one window capture.
    let imageFrames: [CGRect]
    /// Present only when `read --capture-images` was requested. Keeping these
    /// optional preserves the existing JSON contract for normal reads.
    let imagePaths: [String]?
    let imageSHA256: [String]?
    /// Read-scoped parser provenance; never an AX or permanent message ID.
    var nativeObservation: TranscriptNativeObservation.Metadata?
    /// Unencoded evidence retained through the row/fallback merge only.
    let nativeSource: TranscriptNativeObservation.Source?

    var hasImage: Bool {
        imageCount > 0
    }

    var hasAttachment: Bool {
        attachmentCount > 0
    }

    enum CodingKeys: String, CodingKey {
        case author
        case authorSource = "author_source"
        case timeRaw = "time_raw"
        case timeSource = "time_source"
        case body
        case date
        case hasImage = "has_image"
        case imageCount = "image_count"
        case linkCount = "link_count"
        case hasAttachment = "has_attachment"
        case attachmentCount = "attachment_count"
        case imagePaths = "image_paths"
        case imageSHA256 = "image_sha256"
        case nativeObservation = "native_observation"
    }

    init(
        author: String?,
        authorSource: String? = nil,
        authorUnresolvedReason: String? = nil,
        authorRightAligned: Bool = false,
        timeRaw: String?,
        timeSource: String? = nil,
        body: String,
        imageCount: Int = 0,
        linkCount: Int = 0,
        attachmentCount: Int = 0,
        isSystem: Bool,
        logicalTimestamp: Date?,
        date: String? = nil,
        imageFrames: [CGRect] = [],
        imagePaths: [String]? = nil,
        imageSHA256: [String]? = nil,
        nativeObservation: TranscriptNativeObservation.Metadata? = nil,
        nativeSource: TranscriptNativeObservation.Source? = nil
    ) {
        self.author = author
        self.authorSource = authorSource
        self.authorUnresolvedReason = authorUnresolvedReason
        self.authorRightAligned = authorRightAligned
        self.timeRaw = timeRaw
        self.timeSource = timeSource
        self.body = body
        self.imageCount = max(0, imageCount)
        self.linkCount = max(0, linkCount)
        self.attachmentCount = max(0, attachmentCount)
        self.isSystem = isSystem
        self.logicalTimestamp = logicalTimestamp
        self.date = date
        self.imageFrames = imageFrames
        self.imagePaths = imagePaths
        self.imageSHA256 = imageSHA256
        self.nativeObservation = nativeObservation
        self.nativeSource = nativeSource
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(author ?? "(me)", forKey: .author)
        try container.encodeIfPresent(authorSource, forKey: .authorSource)
        try container.encodeIfPresent(timeRaw, forKey: .timeRaw)
        try container.encodeIfPresent(timeSource, forKey: .timeSource)
        try container.encode(body, forKey: .body)
        try container.encodeIfPresent(date, forKey: .date)
        try container.encode(hasImage, forKey: .hasImage)
        try container.encode(imageCount, forKey: .imageCount)
        try container.encode(linkCount, forKey: .linkCount)
        try container.encode(hasAttachment, forKey: .hasAttachment)
        try container.encode(attachmentCount, forKey: .attachmentCount)
        try container.encodeIfPresent(imagePaths, forKey: .imagePaths)
        try container.encodeIfPresent(imageSHA256, forKey: .imageSHA256)
        try container.encodeIfPresent(nativeObservation, forKey: .nativeObservation)
    }

    func withCapturedImages(paths: [String], sha256: [String]) -> TranscriptMessage {
        TranscriptMessage(
            author: author,
            authorSource: authorSource,
            authorUnresolvedReason: authorUnresolvedReason,
            authorRightAligned: authorRightAligned,
            timeRaw: timeRaw,
            timeSource: timeSource,
            body: body,
            imageCount: imageCount,
            linkCount: linkCount,
            attachmentCount: attachmentCount,
            isSystem: isSystem,
            logicalTimestamp: logicalTimestamp,
            date: date,
            imageFrames: imageFrames,
            imagePaths: paths,
            imageSHA256: sha256,
            nativeObservation: nativeObservation,
            nativeSource: nativeSource
        )
    }
}

struct TranscriptSnapshot: Sendable {
    let chat: String
    let fetchedAt: Date
    let messages: [TranscriptMessage]
    /// Visible transcript viewport in AX screen coordinates. Image capture
    /// uses this to reject clipped thumbnails instead of saving a sliver.
    let transcriptFrame: CGRect?
    /// Which path produced these messages, for the profiler summary line only
    /// (the bridge sees nothing else of a read). Absent on the ordinary path:
    ///   cut=<kept>/<rows>     the below-input cut removed rows
    ///   sparse=<msgs>/<rows>  the first parse was sparse and was retried
    ///   held0=<n>/<rows>      of the rows we hold, how many are childless now
    ///   fresh=<rows>          the rows were collected again for the retry
    ///   reparse=<msgs>        what the retry yielded
    ///   fb=<msgs>             the flat text fallback ran
    ///   attrretry=1           one fresh parse for unknown tail authors
    ///   attrcandidate=<a>/<b>  unknown tail before/in candidate (even if rejected)
    ///   attraccepted=0|1      whether the candidate safely improved attribution
    /// Diagnostics only. Nothing reads these to decide anything.
    var readNotes: [(key: String, value: String)] = []

    var count: Int {
        messages.count
    }
}

enum TranscriptReadError: LocalizedError {
    case transcriptContextUnavailable
    /// `cut` is the below-input cut's "<kept>/<rows>" when it removed rows —
    /// "0/83" is the read that comes back empty because every row was cut.
    case noMessageRows(cut: String?)
    case noReadableMessages

    var errorDescription: String? {
        switch self {
        case .transcriptContextUnavailable:
            return "Could not locate chat transcript area."
        case .noMessageRows:
            return "No message rows found in the chat transcript area."
        case .noReadableMessages:
            return "No message body text extracted from transcript container."
        }
    }
}

struct KakaoTalkTranscriptReader {
    private let kakao: KakaoTalkApp
    private let runner: AXActionRunner
    private let interactionMode: ChatWindowInteractionMode

    init(
        kakao: KakaoTalkApp,
        runner: AXActionRunner,
        interactionMode: ChatWindowInteractionMode = .allowUIAutomation
    ) {
        self.kakao = kakao
        self.runner = runner
        self.interactionMode = interactionMode
    }

    func readSnapshot(
        from window: UIElement,
        fallbackChatTitle: String,
        limit: Int,
        includeSystemMessages: Bool = false,
        chatTitleOverride: String? = nil,
        readPhase: ((String) -> Void)? = nil,
        readNote: ((String, String) -> Void)? = nil
    ) throws -> TranscriptSnapshot {
        let referenceDate = Date()
        let readCost = readNote.map { TranscriptReadCost(write: $0) }
        defer { readCost?.emit() }
        readPhase?("context")
        let messageContextResolver = MessageContextResolver(
            kakao: kakao,
            runner: runner,
            interactionMode: interactionMode,
            readCost: readCost
        )
        guard let messageContext = messageContextResolver.resolve(in: window) else {
            throw TranscriptReadError.transcriptContextUnavailable
        }

        return try readSnapshot(
            from: messageContext,
            chatWindow: window,
            fallbackChatTitle: fallbackChatTitle,
            limit: limit,
            includeSystemMessages: includeSystemMessages,
            referenceDate: referenceDate,
            chatTitleOverride: chatTitleOverride,
            readPhase: readPhase,
            readCost: readCost
        )
    }

    func readSnapshot(
        from context: MessageTranscriptContext,
        chatWindow: UIElement,
        fallbackChatTitle: String,
        limit: Int,
        includeSystemMessages: Bool = false,
        referenceDate: Date = Date(),
        chatTitleOverride: String? = nil,
        readPhase: ((String) -> Void)? = nil,
        readCost: TranscriptReadCost? = nil
    ) throws -> TranscriptSnapshot {
        readPhase?("collect")
        let frameCache = FrameCache()
        if readPhase != nil, TranscriptReadEvidenceDiagnostics.enabled {
            frameCache.readEvidence = TranscriptReadEvidenceDiagnostics()
        }
        let collected = collectTranscriptRows(
            from: context.transcriptRoot,
            inputElement: context.inputElement,
            messageLimit: limit,
            frameCache: frameCache,
            readCost: readCost
        )
        let messageRows = collected.rows
        guard !messageRows.isEmpty else {
            throw TranscriptReadError.noMessageRows(cut: collected.cut)
        }

        let extraction = extractMessages(
            from: messageRows,
            transcriptRoot: context.transcriptRoot,
            limit: limit,
            includeSystemMessages: includeSystemMessages,
            referenceDate: referenceDate,
            frameCache: frameCache,
            recollectRows: { cache in
                collectTranscriptRows(
                    from: context.transcriptRoot,
                    inputElement: context.inputElement,
                    messageLimit: limit,
                    frameCache: cache,
                    readCost: readCost
                ).rows
            },
            readPhase: readPhase
        )
        readPhase?("finalize")
        let displayMessages = extraction.messages
        guard !displayMessages.isEmpty else {
            throw TranscriptReadError.noReadableMessages
        }

        return TranscriptSnapshot(
            // 목록 창 패널로 읽었으면 창 제목('카카오톡')이 아니라 확인한 헤더 제목이 방 제목이다.
            chat: chatTitleOverride ?? chatWindow.title ?? fallbackChatTitle,
            fetchedAt: referenceDate,
            messages: displayMessages,
            transcriptFrame: context.transcriptRoot.frame,
            readNotes: (collected.cut.map { [(key: "cut", value: $0)] } ?? []) + extraction.notes
        )
    }

    private func collectTranscriptRows(
        from transcriptRoot: UIElement,
        inputElement: UIElement,
        messageLimit: Int,
        frameCache: FrameCache,
        readCost: TranscriptReadCost? = nil
    ) -> (rows: [UIElement], cut: String?) {
        readCost?.add(.collectCalls)
        let targetRowCount = max(messageLimit * 4, 50)
        var rows: [UIElement] = []
        var evidenceUnknownRoles = 0, evidenceIncompleteChildren = 0, evidenceFallbacks = 0

        // Fast path: every observed KakaoTalk transcript nests rows as
        // AXScrollArea > AXTable > AXRow, so a depth-limited walk over
        // container children reaches them in ~(row count) AX calls. The
        // node-budget BFS below wanders into every bubble's subtree
        // (900-3000 visits at 2-10ms of IPC each ≈ 20s) and is kept only
        // as a fallback for layouts the shallow walk cannot see.
        let containerRoles: Set<String> = [
            kAXScrollAreaRole, kAXTableRole, kAXOutlineRole, kAXListRole, kAXGroupRole,
        ]
        var frontier = [transcriptRoot]
        var depth = 0
        let shallowStarted = readCost?.mark()
        while depth < 4, !frontier.isEmpty, rows.count < targetRowCount {
            var nextFrontier: [UIElement] = []
            for container in frontier {
                // Same single AX children read as before. Failure is counted,
                // but retains the legacy empty-array traversal behavior.
                let children = container.childrenRead()
                if !children.complete { readCost?.add(.collectIncompleteChildren) }
                if !children.complete, frameCache.readEvidence != nil { evidenceIncompleteChildren += 1 }
                for child in children.children {
                    readCost?.add(.collectShallowVisits)
                    guard let role = child.role else {
                        readCost?.add(.collectUnknownRoles)
                        if frameCache.readEvidence != nil { evidenceUnknownRoles += 1 }
                        continue
                    }
                    if role == kAXRowRole {
                        rows.append(child)
                    } else if containerRoles.contains(role) {
                        nextFrontier.append(child)
                    } else {
                        readCost?.add(.collectNonContainers)
                    }
                }
            }
            frontier = nextFrontier
            depth += 1
        }
        // Count only a stop caused by the depth bound, not by the row target.
        if depth == 4, rows.count < targetRowCount {
            readCost?.add(.collectDepthFrontier, frontier.count)
        }
        readCost?.end(.collectShallow, shallowStarted)
        if !rows.isEmpty {
            runner.log("read: transcript rows via shallow container walk depth=\(depth)")
        }

        if rows.isEmpty {
            if frameCache.readEvidence != nil { evidenceFallbacks += 1 }
            let started = readCost?.mark()
            defer { readCost?.end(.collectContainers, started) }
            readCost?.add(.collectFallbackCalls)
            let found = transcriptRoot.findAll(
                roles: [kAXTableRole, kAXOutlineRole, kAXListRole, kAXScrollAreaRole],
                roleLimits: [
                    kAXTableRole: 8,
                    kAXOutlineRole: 8,
                    kAXListRole: 8,
                    kAXScrollAreaRole: 8,
                ],
                maxNodes: 900
            )
            for containers in found.values {
                for container in containers {
                    rows.append(contentsOf: directRowChildren(from: container))
                }
            }
        }

        if rows.isEmpty {
            if frameCache.readEvidence != nil { evidenceFallbacks += 1 }
            let started = readCost?.mark()
            defer { readCost?.end(.collectRows, started) }
            readCost?.add(.collectFallbackCalls)
            let bfsRows = transcriptRoot.findAll(
                role: kAXRowRole,
                limit: max(targetRowCount * 3, 240),
                maxNodes: 3_000
            )
            rows.append(contentsOf: bfsRows)
        }

        if rows.isEmpty {
            if frameCache.readEvidence != nil { evidenceFallbacks += 1 }
            let started = readCost?.mark()
            defer { readCost?.end(.collectCells, started) }
            readCost?.add(.collectFallbackCalls)
            let cells = transcriptRoot.findAll(role: kAXCellRole, limit: max(targetRowCount * 2, 160), maxNodes: 2_000)
            rows.append(contentsOf: cells.compactMap(\.parent))
        }

        let geometryStarted = readCost?.mark()
        let deduplicated = deduplicateElements(rows)
        var filtered = deduplicated
        if let inputFrame = inputElement.frame {
            filtered = deduplicated.filter { row in
                guard let rowFrame = frameCache.frame(of: row) else { return true }
                return rowFrame.maxY <= inputFrame.minY + 20
            }
        }
        readCost?.end(.geometry, geometryStarted)

        let sortStarted = readCost?.mark()
        let sorted = filtered.sorted { lhs, rhs in
            let lhsY = frameCache.frame(of: lhs)?.minY ?? .greatestFiniteMagnitude
            let rhsY = frameCache.frame(of: rhs)?.minY ?? .greatestFiniteMagnitude
            if lhsY == rhsY {
                let lhsX = frameCache.frame(of: lhs)?.minX ?? .greatestFiniteMagnitude
                let rhsX = frameCache.frame(of: rhs)?.minX ?? .greatestFiniteMagnitude
                return lhsX < rhsX
            }
            return lhsY < rhsY
        }
        readCost?.end(.sort, sortStarted)

        let recentWindow = max(messageLimit * 6, 80)
        let recentRows = Array(sorted.suffix(recentWindow))
        readCost?.add(.rawRows, rows.count)
        readCost?.add(.uniqueRows, deduplicated.count)
        readCost?.add(.filteredRows, sorted.count)
        readCost?.add(.recentRows, recentRows.count)
        runner.log("read: transcript rows raw=\(rows.count), unique=\(deduplicated.count), filtered=\(sorted.count), recent=\(recentRows.count)")
        // The cut removes nothing when the input really sits under the
        // transcript. When it does remove rows, say how many: a resolver that
        // took a message bubble for the input cuts at the TOP of the transcript
        // and the newest rows are the ones that go (local repro 2026-09-19:
        // 5/59 -> 3-message parse + fallback, 0/83 -> empty read).
        let cut = filtered.count < deduplicated.count ? "\(filtered.count)/\(deduplicated.count)" : nil
        if let evidence = frameCache.readEvidence {
            // These describe the selected pass's observed collection, not a
            // complete conversation inventory or permission to mint IDs.
            evidence.setCollection([rows.count, deduplicated.count, sorted.count, recentRows.count,
                deduplicated.count - filtered.count, evidenceUnknownRoles, evidenceIncompleteChildren,
                depth == 4 && rows.count < targetRowCount ? frontier.count : 0,
                rows.count >= targetRowCount && !frontier.isEmpty ? 1 : 0, evidenceFallbacks,
                sorted.count - recentRows.count])
            frameCache.lastCollectedRow = recentRows.last?.axElement
        }
        return (recentRows, cut)
    }

    private func extractMessages(
        from rows: [UIElement],
        transcriptRoot: UIElement,
        limit: Int,
        includeSystemMessages: Bool,
        referenceDate: Date,
        frameCache: FrameCache,
        recollectRows: (FrameCache) -> [UIElement],
        readPhase: ((String) -> Void)? = nil
    ) -> (messages: [TranscriptMessage], notes: [(key: String, value: String)]) {
        /// Certification belongs to the selected parse, not to the entire retry
        /// history. These are eligibility states only; the final source/geometry
        /// reconciliation must still prove every returned physical row.
        enum TranscriptParseProvenance {
            case initial, freshSparse, heldSparse, retainedAfterSparseFailure, attributionRecovery, fallbackMixed

            var permitsCertificate: Bool {
                switch self {
                case .initial, .freshSparse: return true
                case .heldSparse, .retainedAfterSparseFailure, .attributionRecovery, .fallbackMixed: return false
                }
            }
        }

        struct TranscriptParsePass {
            var messages: [TranscriptMessage]
            let frameCache: FrameCache
            let observationSources: TranscriptObservationSources?
            let evidence: TranscriptReadEvidenceDiagnostics.Snapshot?
            var provenance: TranscriptParseProvenance
        }

        // Cost ownership spans every attempted row parse, not only the selected
        // pass. The flat fallback is timed separately; no UI value is retained.
        let parseCost = readPhase.map { _ in TranscriptParseCost() }
        var notes: [(key: String, value: String)] = []
        let observationsEnabled = TranscriptNativeObservation.isEnabled
        let initialSources = observationsEnabled ? TranscriptObservationSources() : nil
        func parsePass(from rows: [UIElement], cache: FrameCache,
                       sources: TranscriptObservationSources?, provenance: TranscriptParseProvenance) -> TranscriptParsePass {
            cache.observationSources = sources
            cache.parseCost = parseCost
            parseCost?.add(.passes)
            switch provenance {
            case .initial: parseCost?.add(.initial)
            case .freshSparse: parseCost?.add(.freshSparse)
            case .heldSparse: parseCost?.add(.heldSparse)
            case .attributionRecovery: parseCost?.add(.attribution)
            case .retainedAfterSparseFailure, .fallbackMixed: break
            }
            cache.readEvidence?.resetParsing()
            let messages = parseMessages(from: rows, transcriptRoot: transcriptRoot, limit: limit,
                includeSystemMessages: includeSystemMessages, referenceDate: referenceDate, frameCache: cache)
            return TranscriptParsePass(
                messages: messages, frameCache: cache, observationSources: sources,
                evidence: cache.readEvidence?.snapshot(), provenance: provenance
            )
        }
        // Each row analysis costs ~30ms of AX round-trips, so the floor of 60
        // made every limit-10 read analyze the entire visible transcript.
        // 3x the limit still leaves ample room for date separators, system
        // rows, and image fragments between real messages.
        let analysisBudget = max(limit * 3, 24)
        let rowsToAnalyze = Array(rows.suffix(analysisBudget))
        let fallbackThreshold = max(3, min(limit / 2, 8))

        readPhase?("parse")
        var selected = parsePass(from: rowsToAnalyze, cache: frameCache,
                                 sources: initialSources, provenance: .initial)

        // A sparse parse right after opening means "not loaded yet", not
        // "short chat" — but waiting on the rows we already hold cannot fix it.
        // A freshly opened chat window REBUILDS its transcript table once the
        // chat finishes loading, and the AXRow references collected before that
        // are dead: every one childless, and dead for good. Re-parsing them
        // yields nothing however long we wait, so the read fell through to the
        // flat text fallback — 7-20s, authors unattributed, and few enough
        // messages that a send's identity check refuses the chat.
        //
        // Production, 8.8h on one bridge (2026-09-20, kmsg v1.260919.0 markers):
        // 46 of 590 reads took this path, 45 of them with held0=N/N and a
        // re-parse that yielded 0. They were 55% of all time spent reading.
        //
        // So collect the rows AGAIN and parse those. A fresh FrameCache goes
        // with them: the old one only knows the dead rows' frames.
        if selected.messages.count < fallbackThreshold, rowsToAnalyze.count > selected.messages.count * 2 {
            runner.log("read: sparse parse (\(selected.messages.count) messages from \(rowsToAnalyze.count) rows); re-collecting rows")
            notes.append((key: "sparse", value: "\(selected.messages.count)/\(rowsToAnalyze.count)"))
            readPhase?("sparse.wait")
            Thread.sleep(forTimeInterval: 0.35)
            // How many of the rows we hold are childless now — the signature of
            // the rebuild. One `children` call per row, on this path only.
            readPhase?("sparse.probe")
            let childless = rowsToAnalyze.filter { $0.children.isEmpty }.count
            notes.append((key: "held0", value: "\(childless)/\(rowsToAnalyze.count)"))
            readPhase?("sparse.collect")
            let freshCache = FrameCache()
            if frameCache.readEvidence != nil { freshCache.readEvidence = TranscriptReadEvidenceDiagnostics() }
            let freshSources = observationsEnabled ? TranscriptObservationSources() : nil
            freshCache.observationSources = freshSources
            let freshRows = Array(recollectRows(freshCache).suffix(analysisBudget))
            let useFresh = !freshRows.isEmpty
            if useFresh {
                notes.append((key: "fresh", value: "\(freshRows.count)"))
            }
            readPhase?("sparse.parse")
            let reparsed = parsePass(from: useFresh ? freshRows : rowsToAnalyze,
                cache: useFresh ? freshCache : selected.frameCache,
                sources: useFresh ? freshSources : selected.observationSources,
                provenance: useFresh ? .freshSparse : .heldSparse)
            // Select content and its proof ownership together. A discarded
            // dead-row attempt cannot taint an entirely fresh, coherent pass.
            // A held-row retry or rejected fresh pass still proves no recovery.
            if reparsed.messages.count >= selected.messages.count {
                selected = reparsed
            } else {
                selected.provenance = .retainedAfterSparseFailure
            }
        }

        // A count-healthy parse can still lack bounds for the latest bubble
        // even when its message count looks healthy. Sparse recovery above
        // never runs in that case. Re-collect under this SAME transcript root with a
        // fresh frame cache, once; no focus change, title search or author guess.
        readPhase?("attribution")
        var attributionPass: TranscriptParsePass?
        let attribution = TranscriptAttributionRecovery.recover(selected.messages, evidence: { message in
            let owner: String?
            if message.authorSource == "unattributed" {
                owner = nil
            } else if let author = message.author {
                owner = "peer:\(author)"
            } else {
                owner = ["left-chain", "left-unresolved", "left-time-guard"].contains(message.authorSource ?? "")
                    ? "peer" : "self"
            }
            return TranscriptAttributionRecovery.Row(
                identity: [message.body, message.date ?? "", String(message.imageCount), String(message.linkCount), String(message.attachmentCount)],
                owner: owner, isSystem: message.isSystem,
                boundsMissing: ["missing-frame", "missing-body-frame"].contains(message.authorUnresolvedReason ?? "")
            )
        }, reread: {
            readPhase?("attr.wait")
            Thread.sleep(forTimeInterval: 0.35)
            readPhase?("attr.collect")
            let freshCache = FrameCache()
            if frameCache.readEvidence != nil { freshCache.readEvidence = TranscriptReadEvidenceDiagnostics() }
            let freshSources = observationsEnabled ? TranscriptObservationSources() : nil
            freshCache.observationSources = freshSources
            let freshRows = Array(recollectRows(freshCache).suffix(analysisBudget))
            guard !freshRows.isEmpty else { return [] }
            readPhase?("attr.parse")
            let candidate = parsePass(from: freshRows, cache: freshCache,
                                      sources: freshSources, provenance: .attributionRecovery)
            attributionPass = candidate
            return candidate.messages
        })
        if attribution.attempted {
            // Recovery selects one complete array; it never merges rows.
            // Keep that candidate's cache/source ownership when accepted, but
            // attribution retries retain their existing uncertain proof policy.
            if attribution.accepted, let candidate = attributionPass {
                selected = candidate
            }
            selected.provenance = .attributionRecovery
            notes.append((key: "attrretry", value: "1"))
            notes.append((key: "attrcandidate", value: "\(attribution.unresolvedBefore)/\(attribution.unresolvedAfter)"))
            notes.append((key: "attraccepted", value: attribution.accepted ? "1" : "0"))
        }

        runner.log("read: row parser messages=\(selected.messages.count)")
        if !notes.isEmpty {
            notes.append((key: "reparse", value: "\(selected.messages.count)"))
        }

        if selected.messages.isEmpty || selected.messages.count < fallbackThreshold {
            readPhase?("fallback")
            selected.provenance = .fallbackMixed
            let fallbackStarted = parseCost?.mark()
            parseCost?.add(.fallbackCalls)
            let fallback = extractFallbackMessages(from: transcriptRoot, limit: limit, referenceDate: referenceDate,
                                                   observationSources: selected.observationSources)
            parseCost?.end(.fallback, fallbackStarted)
            runner.log("read: fallback messages=\(fallback.count)")
            selected.messages.append(contentsOf: fallback)
            notes.append((key: "fb", value: "\(fallback.count)"))
        }

        let selectedPass: Int
        switch selected.provenance {
        case .initial: selectedPass = 1
        case .freshSparse: selectedPass = 2
        case .heldSparse: selectedPass = 3
        case .retainedAfterSparseFailure: selectedPass = 4
        case .attributionRecovery: selectedPass = 5
        case .fallbackMixed: selectedPass = 6
        }
        // Keep the existing evidence part1/part2 -> read-detail adjacency.
        // "done" means cost collection ended, not that the read or send succeeded.
        parseCost?.emit(selectedPass: selectedPass)
        guard selected.observationSources != nil else {
            return (Array(deduplicateMessagesPreservingOrder(selected.messages).suffix(limit)), notes)
        }
        let selection = TranscriptNativeObservation.select(selected.messages.map { message in
            TranscriptNativeObservation.Candidate(
                source: message.nativeSource, legacyKey: messageDeduplicationFingerprint(message),
                signature: [message.author ?? "", message.authorSource ?? "", message.timeRaw ?? "", message.date ?? "",
                            message.body, String(message.imageCount), String(message.linkCount), String(message.attachmentCount)]
            )
        }, limit: limit, stable: selected.provenance.permitsCertificate)
        if let evidence = selected.evidence, let sources = selected.observationSources {
            readPhase?("evidence")
            let selectedSources = selection.indices.map { selected.messages[$0].nativeSource }
            let last = selectedSources.last ?? nil
            let lastCollectedRowSelection: Int
            if selected.frameCache.lastCollectedRow == nil { lastCollectedRowSelection = 0 }
            else if sources.matches(last?.row, selected.frameCache.lastCollectedRow) { lastCollectedRowSelection = 1 }
            else if selectedSources.contains(where: { sources.matches($0?.row, selected.frameCache.lastCollectedRow) }) {
                lastCollectedRowSelection = 2
            } else { lastCollectedRowSelection = 3 }
            TranscriptReadEvidenceDiagnostics.emit(snapshot: evidence, pass: selectedPass,
                sources: selectedSources.suffix(3).map { (row: $0?.row, body: $0?.body) },
                lastRowSourcePresent: last?.row != nil, lastBodySourcePresent: last?.body != nil,
                lastCollectedRowCompared: last?.row != nil && selected.frameCache.lastCollectedRow != nil,
                lastCollectedRowMatches: sources.matches(last?.row, selected.frameCache.lastCollectedRow),
                lastCollectedRowSelection: lastCollectedRowSelection,
                readIdentifier: { sources.readIdentifier($0) })
        }
        let observationID = UUID().uuidString.lowercased()
        let observed = selection.indices.enumerated().map { index, sourceIndex in
            var message = selected.messages[sourceIndex]
            message.nativeObservation = .init(id: observationID, index: index, count: selection.indices.count,
                                              order: selection.order, multiplicity: selection.multiplicity)
            return message
        }
        return (observed, notes)
    }

    private func parseMessages(
        from rowsToAnalyze: [UIElement],
        transcriptRoot: UIElement,
        limit: Int,
        includeSystemMessages: Bool,
        referenceDate: Date,
        frameCache: FrameCache
    ) -> [TranscriptMessage] {
        let parseCost = frameCache.parseCost
        let parseStarted = parseCost?.mark()
        defer { parseCost?.end(.parse, parseStarted) }
        // Analyze bottom-up and stop once enough message-yielding rows have
        // surfaced: only the last `limit` messages survive anyway, and each
        // row analysis costs hundreds of AX round-trips. A small margin
        // absorbs rows that dedup or system filtering later removes.
        let yieldTarget = limit + 2
        var reversedAnalyses: [RowAnalysis] = []
        reversedAnalyses.reserveCapacity(min(rowsToAnalyze.count, yieldTarget * 2))
        var yields = 0
        for row in rowsToAnalyze.reversed() {
            let analysis = analyzeRow(row, transcriptRoot: transcriptRoot, referenceDate: referenceDate, frameCache: frameCache)
            reversedAnalyses.append(analysis)
            let yieldsMessage = (analysis.bodyCandidate != nil || !analysis.imageFrames.isEmpty || analysis.hasSynthesizableAttachment)
                && (includeSystemMessages || !analysis.isSystemLikeRow)
            if yieldsMessage {
                yields += 1
            }
            if yields >= yieldTarget {
                // Keep climbing while the topmost analyzed row is a left-side
                // bubble without its own author label: its author lives on an
                // earlier row of the same segment, and cutting here would
                // mislabel it as "(me)".
                let needsAuthorAnchor = analysis.side == .left
                    && analysis.explicitAuthor == nil
                    && !analysis.isSystemLikeRow
                if !needsAuthorAnchor {
                    break
                }
            }
        }
        if reversedAnalyses.count < rowsToAnalyze.count {
            runner.log("read: row analysis early stop after \(reversedAnalyses.count)/\(rowsToAnalyze.count) rows")
        }
        let finalizeStarted = parseCost?.mark()
        defer { parseCost?.end(.messageFinalize, finalizeStarted) }
        var analyses = Array(reversedAnalyses.reversed())
        // The center of a wide outgoing text bubble can fall in the ambiguous
        // band even though its right edge matches every short outgoing bubble
        // exactly. Resolve that geometry before author and time inheritance.
        if analyses.contains(where: { $0.side == .unknown && $0.bodyCandidate?.frame != nil }) {
            let aligned = TranscriptRightEdgeAlignment.resolvedRows(analyses.map { analysis in
                TranscriptRightEdgeAlignment.Row(
                    bodyFrame: analysis.bodyCandidate?.frame, side: analysis.side.rawValue,
                    explicitPeer: analysis.explicitAuthor != nil,
                    richContent: analysis.linkCount > 0 || analysis.imageCount > 0 || analysis.attachmentCount > 0 || analysis.isSystemLikeRow
                )
            }, transcriptFrame: transcriptRoot.frame)
            for index in aligned {
                analyses[index].side = .right
                analyses[index].sideFailure = nil
                analyses[index].rightAligned = true
            }
        }
        let groupTails = resolveGroupTailStamps(analyses)

        var messages: [TranscriptMessage] = []
        messages.reserveCapacity(min(analyses.count, limit * 2))
        var selectedLogs = 0
        var skippedLogs = 0
        var lastKnownTime: String?
        var lastTimeBySide: [MessageSide: String] = [:]
        var leftAnchorAuthor: String?
        var leftAnchorTimeRaw: String?
        var currentDateAnchor: Date?
        // AXHelp tooltip date ("YYYY-MM-DD") carried forward so consecutive
        // messages that share a single time label inherit the same day.
        var lastKnownDate: String?

        for (offset, analysis) in analyses.enumerated() {
            let lastRowEvidence = frameCache.readEvidence.flatMap { evidence in
                frameCache.observationSources?.matches(analysis.nativeSource?.row, frameCache.lastCollectedRow) == true
                    ? evidence : nil
            }
            let side = analysis.side
            // A right-side (our) bubble or a system row ends the other party's
            // run. An unknown side does NOT: it is a non-verdict (the row's AX
            // frame is missing — typical for rows above the rendered viewport),
            // and clearing the anchor on it orphaned the rest of the run as
            // "left-unresolved" whenever a burst straddled the window top.
            if side == .right || analysis.isSystemLikeRow {
                leftAnchorAuthor = nil
                leftAnchorTimeRaw = nil
            }

            // The name label is static text and is readable even when the
            // row's frame is not, so a labelled row with an unknown side still
            // anchors the run. In a 1:1 chat only the other party's bubbles
            // carry a name; our own never do.
            if side != .right,
               let explicitAuthor = analysis.explicitAuthor,
               !analysis.isSystemLikeRow
            {
                leftAnchorAuthor = explicitAuthor
                leftAnchorTimeRaw = analysis.timeRaw
            }

            let bodyCandidate = analysis.bodyCandidate
                ?? analysis.imageFrames.first.map {
                    MessageBodyCandidate(body: "[사진]", frame: $0)
                }
                ?? (analysis.hasSynthesizableAttachment
                    ? MessageBodyCandidate(body: "[파일]", frame: analysis.attachmentFrame)
                    : nil)
            guard let bodyCandidate else {
                lastRowEvidence?.recordLastRowDisposition(.noBody)
                if skippedLogs < 10 {
                    if analysis.isSystemLikeRow {
                        runner.log("read: row[\(offset + 1)] skipped (system row)")
                    } else {
                        runner.log("read: row[\(offset + 1)] skipped (no body text)")
                    }
                    skippedLogs += 1
                }
                continue
            }

            if let parsedDate = parseSystemDate(from: bodyCandidate.body, relativeTo: referenceDate) {
                currentDateAnchor = parsedDate
            }

            if analysis.isSystemLikeRow, !includeSystemMessages {
                lastRowEvidence?.recordLastRowDisposition(.systemFiltered)
                if skippedLogs < 10 {
                    runner.log("read: row[\(offset + 1)] skipped (system-like content)")
                    skippedLogs += 1
                }
                continue
            }
            lastRowEvidence?.recordLastRowDisposition(.emitted)

            if let axHelpDate = analysis.axHelpDate {
                lastKnownDate = axHelpDate
            }
            // The tooltip date rides the time label, i.e. the run's LAST bubble,
            // so an unlabelled bubble's day is on the tail row too. Falling back
            // to the previous row's day stamped a just-after-midnight burst with
            // yesterday's date (talkfriend: ~1 row/day arriving "24h late").
            let resolvedDate = analysis.axHelpDate ?? groupTails[offset]?.date ?? lastKnownDate

            if analysis.isSystemLikeRow {
                let message = TranscriptMessage(
                    author: nil,
                    timeRaw: analysis.timeRaw,
                    body: bodyCandidate.body,
                    imageCount: analysis.imageCount,
                    linkCount: analysis.linkCount,
                    attachmentCount: analysis.attachmentCount,
                    isSystem: true,
                    logicalTimestamp: currentDateAnchor,
                    date: resolvedDate,
                    imageFrames: analysis.imageFrames,
                    nativeSource: analysis.nativeSource
                )
                messages.append(message)
                continue
            }

            let resolvedAuthor = resolveAuthorInSegment(
                analysis: analysis,
                leftAnchorAuthor: leftAnchorAuthor,
                leftAnchorTimeRaw: leftAnchorTimeRaw
            )
            let author = resolvedAuthor.author

            // KakaoTalk prints the time on the LAST bubble of a same-minute,
            // same-sender run, so an unlabelled bubble's minute lives on a
            // LATER row (group-tail), not an earlier one. The backward guess
            // (prev-side/prev-any) is only what is left when no tail label was
            // readable; it stamps the bubble with the previous run's minute —
            // which, right after we replied, is our own minute.
            let resolvedTime: String?
            let timeSource: String?
            if let explicitTime = analysis.timeRaw {
                resolvedTime = explicitTime
                timeSource = "explicit"
                lastKnownTime = explicitTime
                if side != .unknown {
                    lastTimeBySide[side] = explicitTime
                }
            } else if let tail = groupTails[offset] {
                resolvedTime = tail.time
                timeSource = tail.source
            } else if side != .unknown, let sideTime = lastTimeBySide[side] {
                resolvedTime = sideTime
                timeSource = "prev-side"
            } else if let fallbackTime = lastKnownTime {
                resolvedTime = fallbackTime
                timeSource = "prev-any"
            } else {
                resolvedTime = nil
                timeSource = nil
            }

            let message = TranscriptMessage(
                author: author,
                authorSource: resolvedAuthor.source,
                authorUnresolvedReason: resolvedAuthor.source == "unattributed" ? analysis.sideFailure : nil,
                authorRightAligned: analysis.rightAligned,
                timeRaw: resolvedTime,
                timeSource: timeSource,
                body: bodyCandidate.body,
                imageCount: analysis.imageCount,
                linkCount: analysis.linkCount,
                attachmentCount: analysis.attachmentCount,
                isSystem: false,
                logicalTimestamp: logicalTimestamp(
                    for: resolvedTime,
                    dateAnchor: currentDateAnchor,
                    referenceDate: referenceDate
                ),
                date: resolvedDate,
                imageFrames: analysis.imageFrames,
                nativeSource: analysis.nativeSource
            )
            messages.append(message)
            if selectedLogs < 10 {
                runner.log(
                    "read: row[\(offset + 1)] side=\(side.rawValue) author='\(author ?? "(me)")' source=\(resolvedAuthor.source) time='\(resolvedTime ?? "unknown")' timesrc=\(timeSource ?? "none") body='\(bodyCandidate.body.prefix(60))'"
                )
                selectedLogs += 1
            }
        }

        return messages
    }

    /// For every unlabelled message row, the stamp (time + tooltip date) of the
    /// next labelled row on the same side, walking bottom-up. A run ends at a
    /// system row (date separator) or at a labelled row of the opposite side —
    /// KakaoTalk labels the last bubble before a sender change, so an
    /// unlabelled bubble followed by the other sender's labelled bubble is a
    /// label we failed to read, not a group continuation; inheriting across it
    /// would be a guess in the wrong direction too.
    ///
    /// A labelled row whose side could not be measured (no AX frame — typical
    /// for the newest bubble on a window that is still drawing) cannot delimit
    /// a run, but it is still the nearest later label, so it serves as a
    /// second-choice tail ("tail-unknown") until a labelled row with a known
    /// side supersedes it. Without it the burst's leading bubbles fell back to
    /// the previous run's minute and, when the user repeated the same text,
    /// the server folded the new message as a replay (talkfriend 2026-08-22
    /// 00:32, re-observed 3096s). Unlabelled unknown-side rows get nothing
    /// here and fall through to the caller's backward fallback.
    private func resolveGroupTailStamps(_ analyses: [RowAnalysis]) -> [GroupTailStamp?] {
        var stamps = [GroupTailStamp?](repeating: nil, count: analyses.count)
        var carry: [MessageSide: (time: String, date: String?)] = [:]
        var carryUnknown: (time: String, date: String?)?
        for index in stride(from: analyses.count - 1, through: 0, by: -1) {
            let analysis = analyses[index]
            if analysis.isSystemLikeRow {
                carry.removeAll()
                carryUnknown = nil
                continue
            }
            let side = analysis.side
            if let explicitTime = analysis.timeRaw {
                if side == .unknown {
                    carryUnknown = (explicitTime, analysis.axHelpDate)
                } else {
                    carry[side] = (explicitTime, analysis.axHelpDate)
                    carry[side == .left ? .right : .left] = nil
                    carryUnknown = nil
                }
                continue
            }
            guard side != .unknown else { continue }
            if let tail = carry[side] {
                stamps[index] = GroupTailStamp(time: tail.time, date: tail.date, source: "group-tail")
            } else if let tail = carryUnknown {
                stamps[index] = GroupTailStamp(time: tail.time, date: tail.date, source: "tail-unknown")
            }
        }
        return stamps
    }

    private func directRowChildren(from element: UIElement) -> [UIElement] {
        element.children.filter { $0.role == kAXRowRole }
    }

    private func analyzeRow(
        _ row: UIElement,
        transcriptRoot: UIElement,
        referenceDate: Date,
        frameCache: FrameCache
    ) -> RowAnalysis {
        let parseCost = frameCache.parseCost
        let rowStarted = parseCost?.mark()
        defer { parseCost?.end(.rows, rowStarted) }
        parseCost?.add(.rows)
        let structureStarted = parseCost?.mark()
        let rowChildren: [UIElement]
        if let evidence = frameCache.readEvidence {
            // The same children read as the ordinary parser, with its typed
            // completion status retained only for the collection's last row.
            let read = row.childrenRead()
            rowChildren = read.children
            if let last = frameCache.lastCollectedRow, CFEqual(row.axElement, last) {
                evidence.recordLastRowAnalysis(childrenComplete: read.complete)
            }
        } else { rowChildren = row.children }
        let directCells = rowChildren.filter { $0.role == kAXCellRole }
        let containers = directCells.isEmpty ? [row] : directCells
        parseCost?.end(.structure, structureStarted)
        parseCost?.add(.containers, containers.count)

        var bodyCandidates: [MessageBodyCandidate] = []
        var metadataTokensBuffer: [String] = []
        var authorTokensBuffer: [String] = []
        var buttonTitlesBuffer: [String] = []
        var attachmentElements: [UIElement] = []
        var imageCandidates: [(element: UIElement, frame: CGRect, siblingBody: MessageBodyCandidate?)] = []
        var rowHelpDate: String?
        var linkElementCount = 0
        var urlTokenCount = 0

        for container in containers {
            let directStarted = parseCost?.mark()
            var textAreas: [UIElement] = []
            var staticTexts: [UIElement] = []
            var images: [UIElement] = []
            var buttons: [UIElement] = []
            var links: [UIElement] = []
            var hasOtherDirectContent = false

            for child in container.children {
                switch child.role {
                case kAXTextAreaRole:
                    textAreas.append(child)
                case kAXStaticTextRole:
                    staticTexts.append(child)
                case kAXImageRole:
                    images.append(child)
                case kAXButtonRole:
                    buttons.append(child)
                case kAXLinkRole:
                    links.append(child)
                default:
                    hasOtherDirectContent = true
                }
            }

            // Keep the observed sibling relationship before role backfills can
            // introduce descendants (e.g. caption/OCR text inside a photo).
            let hasDirectTextImagePair = !directCells.isEmpty && !hasOtherDirectContent
                && textAreas.count == 1 && images.count == 1
            var siblingBody: MessageBodyCandidate?
            parseCost?.end(.structure, directStarted)

            let missingRoles = [
                textAreas.isEmpty ? kAXTextAreaRole : nil,
                staticTexts.isEmpty ? kAXStaticTextRole : nil,
                images.isEmpty ? kAXImageRole : nil,
                buttons.isEmpty ? kAXButtonRole : nil,
                links.isEmpty ? kAXLinkRole : nil,
            ].compactMap { $0 }

            if !missingRoles.isEmpty {
                // When direct children already yielded body text, the scan
                // only backfills media/metadata roles; keep it shallow so a
                // huge bubble subtree (e.g. mail-notification chats) does not
                // cost a full 140-node walk per row.
                let bodyMissing = textAreas.isEmpty && staticTexts.isEmpty
                let backfillStarted = parseCost?.mark()
                parseCost?.add(.backfillCalls)
                parseCost?.add(.requestedRoles, missingRoles.count)
                if bodyMissing { parseCost?.add(.deepBackfills) }
                let found = container.findAll(
                    roles: Set(missingRoles),
                    roleLimits: [
                        kAXTextAreaRole: 4,
                        kAXStaticTextRole: 8,
                        kAXImageRole: 3,
                        kAXButtonRole: 6,
                        kAXLinkRole: 6,
                    ],
                    maxNodes: bodyMissing ? 140 : 60
                )
                if textAreas.isEmpty { textAreas = found[kAXTextAreaRole] ?? [] }
                if staticTexts.isEmpty { staticTexts = found[kAXStaticTextRole] ?? [] }
                if images.isEmpty { images = found[kAXImageRole] ?? [] }
                if buttons.isEmpty { buttons = found[kAXButtonRole] ?? [] }
                if links.isEmpty { links = found[kAXLinkRole] ?? [] }
                parseCost?.end(.backfill, backfillStarted)
            }

            parseCost?.add(.staticTexts, staticTexts.count)
            parseCost?.add(.buttons, buttons.count)
            parseCost?.add(.textAreas, textAreas.count)
            parseCost?.add(.images, images.count)
            parseCost?.add(.links, links.count)
            let richStarted = parseCost?.mark()
            let contentFrames = (textAreas + links).compactMap { frameCache.frame(of: $0) }
                + images.compactMap { frameCache.frame(of: $0) }.filter { $0.width > 72 || $0.height > 72 }
            let hasRichContent = !links.isEmpty
                || images.contains { image in
                    guard let frame = frameCache.frame(of: image) else { return false }
                    return frame.width > 72 || frame.height > 72
                }
                || textAreas.contains { countURLTokens(in: normalizeBodyText($0.stringValue)) > 0 }
            parseCost?.end(.rich, richStarted)
            let staticStarted = parseCost?.mark()
            for staticText in staticTexts {
                let (rawValue, help) = staticText.valueAndHelp()
                frameCache.readEvidence?.recordHelp(help)
                if rowHelpDate == nil, let help, let parsed = Self.parseHelpDate(help) {
                    rowHelpDate = parsed
                }
                let normalized = normalizeBodyText(rawValue)
                guard !normalized.isEmpty else { continue }
                let tokens = metadataTokens(from: normalized)
                metadataTokensBuffer.append(contentsOf: tokens)
                if tokens.contains(where: isStrongAttachmentMetadataToken) {
                    attachmentElements.append(staticText)
                }
                if isSenderLabel(staticText, in: container, contentFrames: contentFrames,
                                 hasRichContent: hasRichContent, frameCache: frameCache) {
                    authorTokensBuffer.append(contentsOf: tokens)
                }
                urlTokenCount += countURLTokens(in: normalized)
            }

            parseCost?.end(.staticMetadata, staticStarted)
            let buttonsStarted = parseCost?.mark()
            for button in buttons {
                let title = normalizeBodyText(button.title)
                guard !title.isEmpty else { continue }
                buttonTitlesBuffer.append(title)
                if isLikelyAttachmentButtonTitle(title) {
                    attachmentElements.append(button)
                }
                urlTokenCount += countURLTokens(in: title)
            }

            parseCost?.end(.buttons, buttonsStarted)
            let bodyStarted = parseCost?.mark()
            linkElementCount += links.count

            for textArea in textAreas {
                let normalized = normalizeBodyText(textArea.stringValue)
                guard !normalized.isEmpty else { continue }
                urlTokenCount += countURLTokens(in: normalized)

                var resolved = normalized
                if shouldPromoteLinkTitle(for: normalized),
                   let fullLink = bestLinkTitle(from: textArea) ?? bestLinkTitle(from: container)
                {
                    if isURLOnlyText(normalized) {
                        resolved = fullLink
                    } else if !normalized.contains(fullLink) {
                        resolved = "\(normalized)\n\(fullLink)"
                    }
                    runner.log("read: link title used as fallback")
                }

                let candidate = MessageBodyCandidate(body: resolved, frame: frameCache.frame(of: textArea),
                                                     nativeBody: frameCache.observationSources?.identity(of: textArea))
                bodyCandidates.append(candidate)
                if hasDirectTextImagePair { siblingBody = candidate }
            }

            for image in images {
                if let frame = frameCache.frame(of: image) {
                    imageCandidates.append((image, frame, siblingBody))
                }
            }

            if textAreas.isEmpty, let linkBody = bestLinkBodyCandidate(from: container) {
                // A cell spans both sides of the transcript. Only the actual
                // card/link bounds can identify an outgoing shared bubble.
                bodyCandidates.append(linkBody)
                linkElementCount = max(linkElementCount, 1)
            }
            parseCost?.end(.bodyLinks, bodyStarted)
        }

        let finalizeStarted = parseCost?.mark()
        defer { parseCost?.end(.rowFinalize, finalizeStarted) }
        let bestBody = deduplicateBodyCandidates(bodyCandidates).max { lhs, rhs in
            scoreBodyCandidate(lhs.body) < scoreBodyCandidate(rhs.body)
        }

        let uniqueMetadataTokens = deduplicatePreservingOrder(metadataTokensBuffer)
        let uniqueButtonTitles = deduplicatePreservingOrder(buttonTitlesBuffer)
        let metadata = parseRowMetadata(tokens: metadataTokensBuffer, authorTokens: authorTokensBuffer)
        let cachedRowFrame = frameCache.frame(of: row)
        let attachmentMetadataCount = uniqueMetadataTokens.filter(isLikelyAttachmentMetadataToken).count
        let attachmentActionCount = uniqueButtonTitles.filter(isLikelyAttachmentButtonTitle).count
        // Attachments are non-image files; images are reported separately via imageCount.
        let attachmentCount = attachmentMetadataCount + attachmentActionCount
        let imageFrames = imageCandidates.compactMap { candidate -> CGRect? in
            // Only remove a leaf decoration paired with the selected plain
            // body in the very same cell. Retain sender-label evidence above:
            // this correction must not loosen the existing metadata guards.
            if imageCandidates.count == 1, linkElementCount == 0, urlTokenCount == 0,
               attachmentCount == 0,
               let bestBody, let sibling = candidate.siblingBody,
               sibling.body == bestBody.body, sibling.frame == bestBody.frame,
               isPlainTextBubbleBackground(candidate.frame, body: bestBody),
               isLeafImage(candidate.element) {
                return nil
            }
            return candidate.frame
        }
        let messageImageFrames = likelyMessageImageFrames(
            imageFrames,
            bodyFrame: bestBody?.frame,
            rowFrame: cachedRowFrame,
            transcriptRoot: transcriptRoot
        )
        let hasStrongAttachment = uniqueMetadataTokens.contains(where: isStrongAttachmentMetadataToken)
            || attachmentActionCount > 0
        let hasSynthesizableAttachment = bestBody == nil && messageImageFrames.isEmpty && hasStrongAttachment
        let attachmentFrame: CGRect? = hasSynthesizableAttachment
            ? attachmentElements.lazy.compactMap { frameCache.frame(of: $0) }.first
            : nil
        let imageBundleFrame: CGRect? = messageImageFrames.reduce(nil) { partial, frame in
            guard let partial else { return frame }
            return partial.union(frame)
        }
        let hasUnmeasuredLink = linkElementCount > 0 && bestBody?.frame == nil && messageImageFrames.isEmpty
        let hasUnmeasuredAttachment = hasSynthesizableAttachment && attachmentFrame == nil
        let sideEvidence = inferMessageSide(
            bodyFrame: bestBody?.frame ?? imageBundleFrame ?? attachmentFrame,
            hasTextBody: bestBody?.frame != nil,
            imageFrames: messageImageFrames,
            rowFrame: cachedRowFrame,
            transcriptRoot: transcriptRoot
        )
        let side: MessageSide = hasUnmeasuredLink ? .unknown : hasUnmeasuredAttachment ? .unknown : sideEvidence.side
        let sideFailure = hasUnmeasuredLink
            ? "unmeasured-link"
            : hasUnmeasuredAttachment ? "unmeasured-attachment" : sideEvidence.failure
        let systemLikeRow = isLikelySystemRow(
            metadataTokens: uniqueMetadataTokens,
            buttonTitles: uniqueButtonTitles,
            bodyCandidate: bestBody,
            hasMessageImages: !messageImageFrames.isEmpty,
            referenceDate: referenceDate
        )
        return RowAnalysis(
            bodyCandidate: bestBody,
            explicitAuthor: metadata.author,
            timeRaw: metadata.timeRaw,
            side: side,
            rowFrame: cachedRowFrame,
            imageFrames: messageImageFrames,
            linkCount: max(linkElementCount, urlTokenCount),
            attachmentCount: attachmentCount,
            isSystemLikeRow: systemLikeRow,
            axHelpDate: rowHelpDate,
            sideFailure: sideFailure,
            nativeSource: frameCache.observationSources.map { sources in
                TranscriptNativeObservation.Source(
                    row: sources.identity(of: row), body: bestBody?.nativeBody,
                    rowFrame: cachedRowFrame, bodyFrame: bestBody?.frame,
                    origin: .rowParser,
                    ambiguous: Set(bodyCandidates.compactMap(\.nativeBody)).count != 1
                        || bodyCandidates.contains { $0.nativeBody == nil }
                )
            },
            attachmentFrame: attachmentFrame,
            hasSynthesizableAttachment: hasSynthesizableAttachment
        )
    }

    private func extractFallbackMessages(from transcriptRoot: UIElement, limit: Int, referenceDate: Date,
                                         observationSources: TranscriptObservationSources? = nil) -> [TranscriptMessage] {
        var messages: [TranscriptMessage] = []
        let textAreas = transcriptRoot.findAll(role: kAXTextAreaRole, limit: max(limit * 80, 1_200), maxNodes: 6_000)
        let recentTextAreas = Array(sortElementsByReadingOrder(textAreas).suffix(max(limit * 20, 240)))
        for textArea in recentTextAreas {
            let normalized = normalizeBodyText(textArea.stringValue)
            guard !normalized.isEmpty else { continue }

            var resolved = normalized
            if shouldPromoteLinkTitle(for: normalized), let fullLink = bestLinkTitle(from: textArea) {
                if isURLOnlyText(normalized) {
                    resolved = fullLink
                } else if !normalized.contains(fullLink) {
                    resolved = "\(normalized)\n\(fullLink)"
                }
                runner.log("read: fallback link title used")
            }
            let row = firstAncestor(of: textArea, role: kAXRowRole, maxHops: 6)
            let metadata = row.map { extractRowMetadata(from: $0, transcriptRoot: transcriptRoot, referenceDate: referenceDate) } ?? RowMetadata(author: nil, timeRaw: nil)
            messages.append(
                TranscriptMessage(
                    author: metadata.author,
                    // The fallback extractor has no side information at all, so
                    // a nil author here is the same non-verdict as side unknown.
                    authorSource: metadata.author == nil ? "unattributed" : "fallback-metadata",
                    timeRaw: metadata.timeRaw,
                    body: resolved,
                    linkCount: countURLTokens(in: resolved),
                    isSystem: false,
                    logicalTimestamp: logicalTimestamp(
                        for: metadata.timeRaw,
                        dateAnchor: nil,
                        referenceDate: referenceDate
                    ),
                    date: row.flatMap { axHelpDate(in: $0) },
                    nativeSource: observationSources.map { sources in
                        TranscriptNativeObservation.Source(row: row.map { sources.identity(of: $0) },
                            body: sources.identity(of: textArea), rowFrame: nil, bodyFrame: nil,
                            origin: .fallback, ambiguous: row == nil)
                    }
                )
            )
        }

        if messages.isEmpty {
            let links = transcriptRoot.findAll(where: { $0.role == kAXLinkRole }, limit: max(limit * 40, 320), maxNodes: 4_000)
            let recentLinks = Array(sortElementsByReadingOrder(links).suffix(max(limit * 10, 80)))
            for link in recentLinks {
                let title = normalizeBodyText(link.title ?? link.stringValue)
                if !title.isEmpty {
                    messages.append(
                        TranscriptMessage(
                            author: nil,
                            authorSource: "unattributed",
                            timeRaw: nil,
                            body: title,
                            linkCount: max(1, countURLTokens(in: title)),
                            isSystem: false,
                            logicalTimestamp: nil,
                            date: nil
                        )
                    )
                }
            }
        }

        // Flat fallback cannot certify physical multiplicity. Keep its legacy
        // content-dedup/limit boundary even when source overlap is recorded.
        return Array(deduplicateMessagesPreservingOrder(messages).suffix(limit))
    }

    private func extractRowMetadata(from row: UIElement, transcriptRoot: UIElement, referenceDate: Date) -> RowMetadata {
        // Fallback reads must not resurrect a card title as an author after the
        // regular row parser rejected it. analyzeRow does not mutate the UI.
        let analysis = analyzeRow(row, transcriptRoot: transcriptRoot, referenceDate: referenceDate, frameCache: FrameCache())
        return RowMetadata(author: analysis.side == .right ? nil : analysis.explicitAuthor, timeRaw: analysis.timeRaw)
    }

    private func isSenderLabel(
        _ label: UIElement,
        in container: UIElement,
        contentFrames: [CGRect],
        hasRichContent: Bool,
        frameCache: FrameCache
    ) -> Bool {
        var cursor = label.parent
        var hops = 0
        var direct = false
        var reachedContainer = false
        var insideContent = false
        while let ancestor = cursor, hops < 8 {
            if CFEqual(ancestor.axElement, container.axElement) {
                direct = hops == 0
                reachedContainer = true
                break
            }
            if [kAXLinkRole, kAXTextAreaRole, kAXButtonRole, kAXImageRole].contains(ancestor.role ?? "") {
                insideContent = true
            }
            cursor = ancestor.parent
            hops += 1
        }
        return TranscriptAuthorEvidence.isSenderLabel(
            labelFrame: frameCache.frame(of: label),
            contentFrames: contentFrames,
            isDirectMetadata: direct,
            isInsideContent: insideContent || !reachedContainer,
            hasRichContent: hasRichContent
        )
    }

    private func parseRowMetadata(tokens: [String], authorTokens: [String]) -> RowMetadata {
        let eligibleAuthors = Set(authorTokens)
        let uniqueTokens = deduplicatePreservingOrder(tokens)
        var author: String?
        var timeRaw: String?

        for token in uniqueTokens {
            if let parsedTime = extractTimeToken(from: token) {
                timeRaw = parsedTime
                continue
            }

            if isLikelyCountToken(token)
                || isLikelySystemMetadataToken(token)
                || isLikelyAttachmentMetadataToken(token)
                || isLikelyBubbleStatusToken(token)
            {
                continue
            }

            if author == nil, eligibleAuthors.contains(token) {
                author = token
            }
        }

        return RowMetadata(author: author, timeRaw: timeRaw)
    }

    private func metadataTokens(from text: String) -> [String] {
        text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func extractTimeToken(from token: String) -> String? {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let meridiemRange = trimmed.range(
            of: #"(오전|오후)\s*([1-9]|1[0-2]):[0-5][0-9]"#,
            options: .regularExpression
        ) {
            return String(trimmed[meridiemRange])
        }

        let parts = trimmed.split(whereSeparator: \.isWhitespace)
        for part in parts {
            let normalized = String(part).trimmingCharacters(in: .punctuationCharacters)
            if normalized.range(
                of: #"^([01]?[0-9]|2[0-3]):[0-5][0-9]$"#,
                options: .regularExpression
            ) != nil {
                return normalized
            }
        }

        return nil
    }

    private func isLikelyCountToken(_ token: String) -> Bool {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return trimmed.unicodeScalars.allSatisfy { CharacterSet.decimalDigits.contains($0) }
    }

    private func isLikelySystemMetadataToken(_ token: String) -> Bool {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        if trimmed.range(of: #"^\d{4}-\d{2}-\d{2}"#, options: .regularExpression) != nil {
            return true
        }
        if trimmed.range(of: #"^\d{4}[./-]\d{1,2}[./-]\d{1,2}"#, options: .regularExpression) != nil {
            return true
        }
        if trimmed.range(of: #"^\d{1,2}월\s*\d{1,2}일"#, options: .regularExpression) != nil {
            return true
        }

        return false
    }

    /// Status labels KakaoTalk draws on the bubble itself, not sender names.
    ///
    /// They surface as their own `AXStaticText` inside the row, so on a bubble
    /// that carries no name label of its own — every message after the first in
    /// a run by the same person — the label becomes the first metadata token and
    /// is taken as the author. A peer editing one message made `read`/`watch`
    /// report `"author":"수정됨"`, and a consumer that trusts author as the
    /// freshly-read peer name overwrote a stored chat title with it (talkfriend,
    /// 2026-08-06). Dropping the token leaves the author empty so the left-anchor
    /// chain supplies the real name — which is correct, since a bubble without a
    /// name label belongs to whoever owns the run.
    private func isLikelyBubbleStatusToken(_ token: String) -> Bool {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        return Self.bubbleStatusLabels.contains(trimmed.lowercased())
    }

    private static let bubbleStatusLabels: Set<String> = [
        "수정됨",
        "삭제된 메시지",
        "삭제된 메시지입니다",
        "안읽음",
        "읽지 않음",
        "edited",
        "deleted message",
        "unread"
    ]

    private func isStrongAttachmentMetadataToken(_ token: String) -> Bool {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        let lowered = trimmed.lowercased()
        if lowered.hasPrefix("expiry") || lowered.hasPrefix("size:") {
            return true
        }
        if lowered.contains("만료") || lowered.contains("용량") {
            return true
        }
        if lowered.range(
            of: #"\.(pdf|png|jpe?g|gif|webp|heic|bmp|zip|hwp|docx?|pptx?|xlsx?)$"#,
            options: .regularExpression
        ) != nil {
            return true
        }

        return false
    }

    private func isLikelyAttachmentMetadataToken(_ token: String) -> Bool {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed == "·" {
            return true
        }
        return isStrongAttachmentMetadataToken(trimmed)
    }

    private func isLikelyAttachmentButtonTitle(_ title: String) -> Bool {
        let lowered = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lowered.isEmpty else { return false }
        if lowered == "save" || lowered == "save as" {
            return true
        }
        if lowered == "저장" || lowered == "다른 이름으로 저장" {
            return true
        }
        return false
    }

    private func isPlainTextBubbleBackground(_ image: CGRect, body: MessageBodyCandidate) -> Bool {
        guard let text = body.frame,
              image.width >= 48, image.height >= 48,
              [image, text].allSatisfy({ frame in
                  [frame.origin.x, frame.origin.y, frame.width, frame.height].allSatisfy(\.isFinite)
                      && frame.width > 0 && frame.height > 0
              }),
              !body.body.isEmpty,
              !["사진", "[사진]", "동영상", "[동영상]", "photo", "[photo]", "video", "[video]",
                "이모티콘", "[이모티콘]", "emoticon", "[emoticon]", "sticker", "[sticker]"].contains(body.body.lowercased()),
              !isLikelyAttachmentMetadataToken(body.body)
        else { return false }
        // Measured text-bubble chrome: L5/T8/R8/B7. One point allows AX
        // rounding; broad containment would also swallow real captioned media.
        let insets = [text.minX - image.minX, text.minY - image.minY,
                      image.maxX - text.maxX, image.maxY - text.maxY]
        return zip(insets, [CGFloat(5), 8, 8, 7]).allSatisfy { abs($0 - $1) <= 1 }
    }

    private func isLeafImage(_ image: UIElement) -> Bool {
        // One shallow query, only after the structural/geometry checks pass.
        // Never descend into a real image's accessibility content. Failed AX
        // reads must not turn an unknown image into a proven decoration.
        do {
            let children: [AXUIElement] = try image.attribute(kAXChildrenAttribute)
            return children.isEmpty
        } catch AccessibilityError.axError(let error) {
            return error == .attributeUnsupported
        } catch {
            return false
        }
    }

    private func likelyMessageImageFrames(
        _ imageFrames: [CGRect],
        bodyFrame: CGRect?,
        rowFrame: CGRect?,
        transcriptRoot: UIElement
    ) -> [CGRect] {
        imageFrames.filter { frame in
            isLikelyMessageImageFrame(
                frame,
                bodyFrame: bodyFrame,
                rowFrame: rowFrame,
                transcriptFrame: transcriptRoot.frame
            )
        }
    }

    private func isLikelyMessageImageFrame(
        _ frame: CGRect,
        bodyFrame: CGRect?,
        rowFrame: CGRect?,
        transcriptFrame: CGRect?
    ) -> Bool {
        guard frame.width >= 48, frame.height >= 48, frame.width * frame.height >= 2_304 else {
            return false
        }

        if let bodyFrame,
           frame.maxX + 10 < bodyFrame.minX,
           frame.width <= 72,
           frame.height <= 72
        {
            return false
        }

        if let rowFrame, !rowFrame.intersects(frame) {
            return false
        }

        if let transcriptFrame, !transcriptFrame.intersects(frame) {
            return false
        }

        return true
    }

    private func isLikelySystemRow(
        metadataTokens: [String],
        buttonTitles: [String],
        bodyCandidate: MessageBodyCandidate?,
        hasMessageImages: Bool,
        referenceDate: Date
    ) -> Bool {
        if let body = bodyCandidate?.body, parseSystemDate(from: body, relativeTo: referenceDate) != nil {
            return true
        }
        // Photo/bundle rows with save buttons or file metadata are real messages,
        // never system dividers.
        if hasMessageImages {
            return false
        }
        // Real file attachments (filename/expiry/size metadata or save actions)
        // are user/peer messages and must not be dropped as system rows.
        let hasStrongAttachment = metadataTokens.contains(where: isStrongAttachmentMetadataToken)
            || buttonTitles.contains(where: isLikelyAttachmentButtonTitle)
        if hasStrongAttachment {
            return false
        }
        let hasAttachmentMetadata = metadataTokens.contains(where: isLikelyAttachmentMetadataToken)
        if bodyCandidate == nil && hasAttachmentMetadata {
            return true
        }
        return false
    }

    private func inferMessageSide(
        bodyFrame: CGRect?,
        hasTextBody: Bool = true,
        imageFrames: [CGRect],
        rowFrame: CGRect?,
        transcriptRoot: UIElement
    ) -> (side: MessageSide, failure: String?) {
        // Only compare image positions against bodyFrame when bodyFrame is a
        // text bubble. On a multi-photo bundle (bestBody == nil), sibling tiles
        // sit side by side inside the same bubble; comparing tile 2 against
        // tile 1 falsely classified peer photo bundles as outgoing (.right).
        if hasTextBody, let bodyF = bodyFrame {
            for imageFrame in imageFrames {
                if imageFrame.midX + 10 < bodyF.minX {
                    return (.left, nil)
                }
                if imageFrame.midX > bodyF.maxX + 10 {
                    return (.right, nil)
                }
            }
        }

        let referenceFrame = bodyFrame ?? rowFrame
        guard let candidateFrame = referenceFrame, let transcriptFrame = transcriptRoot.frame else {
            return (.unknown, "missing-frame")
        }

        let ratio = (candidateFrame.midX - transcriptFrame.minX) / max(transcriptFrame.width, 1)
        if ratio <= 0.56 {
            return (.left, nil)
        }
        if ratio >= 0.62 {
            return (.right, nil)
        }
        // A row spans the transcript and is not the measured bubble. Preserve
        // missing-body evidence separately from a genuinely centered body.
        return (.unknown, bodyFrame == nil ? "missing-body-frame" : "ambiguous-geometry")
    }

    private func resolveAuthorInSegment(
        analysis: RowAnalysis,
        leftAnchorAuthor: String?,
        leftAnchorTimeRaw: String?
    ) -> (author: String?, source: String) {
        // Content metadata can never turn a measured outgoing bubble into a
        // peer message, even if KakaoTalk exposes an unexpected sender label.
        if analysis.side == .right {
            return (nil, "default-me")
        }

        if let explicitAuthor = analysis.explicitAuthor {
            return (explicitAuthor, "explicit")
        }

        // side == .unknown means the AX frames needed for the side judgment
        // were missing (typically a half-rendered window right after a failed
        // read). That is a non-verdict, not "ours": folding it into default-me
        // misattributed 39/50 rows and lost user messages downstream
        // (talkfriend 2026-08-14). Keep author nil but mark it distinguishable.
        if analysis.side == .unknown {
            return (nil, "unattributed")
        }

        guard let anchorAuthor = leftAnchorAuthor else {
            return (nil, "left-unresolved")
        }

        guard isForwardTimeProgress(anchorTimeRaw: leftAnchorTimeRaw, candidateTimeRaw: analysis.timeRaw) else {
            return (nil, "left-time-guard")
        }

        return (anchorAuthor, "left-chain")
    }

    private func isForwardTimeProgress(anchorTimeRaw: String?, candidateTimeRaw: String?) -> Bool {
        guard
            let anchorMinutes = minuteOfDay(from: anchorTimeRaw),
            let candidateMinutes = minuteOfDay(from: candidateTimeRaw)
        else {
            return true
        }

        return candidateMinutes >= anchorMinutes
    }

    private func minuteOfDay(from timeRaw: String?) -> Int? {
        guard let timeRaw else { return nil }
        let trimmed = timeRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let meridiemRange = trimmed.range(
            of: #"(오전|오후)\s*([1-9]|1[0-2]):([0-5][0-9])"#,
            options: .regularExpression
        ) {
            let token = String(trimmed[meridiemRange])
                .replacingOccurrences(of: "오전", with: "")
                .replacingOccurrences(of: "오후", with: "")
                .trimmingCharacters(in: .whitespaces)
            let parts = token.split(separator: ":")
            guard parts.count == 2,
                  let hourPart = Int(parts[0]),
                  let minutePart = Int(parts[1])
            else {
                return nil
            }

            var hour = hourPart % 12
            if trimmed.contains("오후") {
                hour += 12
            }
            return hour * 60 + minutePart
        }

        if let range = trimmed.range(
            of: #"([01]?[0-9]|2[0-3]):([0-5][0-9])"#,
            options: .regularExpression
        ) {
            let token = String(trimmed[range])
            let parts = token.split(separator: ":")
            guard parts.count == 2,
                  let hour = Int(parts[0]),
                  let minute = Int(parts[1])
            else {
                return nil
            }
            return hour * 60 + minute
        }

        return nil
    }

    private func logicalTimestamp(for timeRaw: String?, dateAnchor: Date?, referenceDate: Date) -> Date? {
        guard let messageMinuteOfDay = minuteOfDay(from: timeRaw) else {
            return nil
        }

        let calendar = Calendar.current
        if let dateAnchor {
            let startOfDay = calendar.startOfDay(for: dateAnchor)
            return calendar.date(byAdding: .minute, value: messageMinuteOfDay, to: startOfDay)
        }

        guard let referenceMinuteOfDay = minuteOfDay(from: formattedTime(from: referenceDate)),
              messageMinuteOfDay <= referenceMinuteOfDay
        else {
            return nil
        }

        let startOfDay = calendar.startOfDay(for: referenceDate)
        return calendar.date(byAdding: .minute, value: messageMinuteOfDay, to: startOfDay)
    }

    private func formattedTime(from date: Date) -> String {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        guard let hour = components.hour, let minute = components.minute else {
            return ""
        }
        return String(format: "%02d:%02d", hour, minute)
    }

    private func parseSystemDate(from text: String, relativeTo referenceDate: Date) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let calendar = Calendar.current
        let normalized = trimmed
            .replacingOccurrences(of: ".", with: "-")
            .replacingOccurrences(of: "/", with: "-")

        if let match = normalized.range(
            of: #"^(\d{4})-(\d{1,2})-(\d{1,2})(?:\s+\S+)?$"#,
            options: .regularExpression
        ) {
            let token = String(normalized[match])
            let parts = token.split(whereSeparator: { $0 == "-" || $0 == " " })
            guard parts.count >= 3,
                  let year = Int(parts[0]),
                  let month = Int(parts[1]),
                  let day = Int(parts[2])
            else {
                return nil
            }
            return calendar.date(from: DateComponents(year: year, month: month, day: day))
        }

        if let match = trimmed.range(
            of: #"^(\d{1,2})월\s*(\d{1,2})일(?:\s+\S+)?$"#,
            options: .regularExpression
        ) {
            let token = String(trimmed[match])
            let numbers = token
                .split(whereSeparator: { !$0.isNumber })
                .compactMap { Int($0) }
            guard numbers.count >= 2 else {
                return nil
            }

            let referenceYear = calendar.component(.year, from: referenceDate)
            let month = numbers[0]
            let day = numbers[1]
            guard var candidate = calendar.date(from: DateComponents(year: referenceYear, month: month, day: day)) else {
                return nil
            }

            if candidate.timeIntervalSince(referenceDate) > 86_400 * 2,
               let adjusted = calendar.date(byAdding: .year, value: -1, to: candidate)
            {
                candidate = adjusted
            }

            return candidate
        }

        return nil
    }

    /// Parse the AXHelp tooltip KakaoTalk attaches to a message's time label,
    /// e.g. "2026. 6. 2." -> "2026-06-02".
    private static func parseHelpDate(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = trimmed.range(
            of: #"(\d{4})\.\s*(\d{1,2})\.\s*(\d{1,2})\.?"#,
            options: .regularExpression
        ) else {
            return nil
        }
        let numbers = trimmed[match]
            .split(whereSeparator: { !$0.isNumber })
            .compactMap { Int($0) }
        guard numbers.count >= 3 else { return nil }
        return String(format: "%04d-%02d-%02d", numbers[0], numbers[1], numbers[2])
    }

    /// Scan a row's static texts for the first AXHelp date tooltip.
    /// Used by the fallback message path, which lacks the per-row analysis.
    private func axHelpDate(in row: UIElement) -> String? {
        let staticTexts = row.findAll(role: kAXStaticTextRole, limit: 12, maxNodes: 240)
        for staticText in staticTexts {
            if let help = staticText.helpText, let parsed = Self.parseHelpDate(help) {
                return parsed
            }
        }
        return nil
    }

    private func firstAncestor(of element: UIElement, role: String, maxHops: Int) -> UIElement? {
        var cursor: UIElement? = element
        var hops = 0

        while let current = cursor, hops <= maxHops {
            if current.role == role {
                return current
            }
            cursor = current.parent
            hops += 1
        }

        return nil
    }

    private func bestLinkTitle(from element: UIElement) -> String? {
        bestLinkBodyCandidate(from: element)?.body
    }

    private func bestLinkBodyCandidate(from element: UIElement) -> MessageBodyCandidate? {
        let links = element.findAll(where: { $0.role == kAXLinkRole }, limit: 4, maxNodes: 120)
        return links.compactMap { link -> MessageBodyCandidate? in
            let title = normalizeBodyText(link.title ?? link.stringValue)
            guard !title.isEmpty else { return nil }
            return MessageBodyCandidate(body: title, frame: link.frame)
        }.max { $0.body.count < $1.body.count }
    }

    private func normalizeBodyText(_ text: String?) -> String {
        guard let text else { return "" }
        let canonical = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let lines = canonical
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }

        let joined = lines.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return joined
    }

    private func deduplicatePreservingOrder(_ values: [String]) -> [String] {
        var seen = Set<String>()
        var unique: [String] = []
        unique.reserveCapacity(values.count)

        for value in values {
            guard !value.isEmpty else { continue }
            if seen.contains(value) { continue }
            seen.insert(value)
            unique.append(value)
        }

        return unique
    }

    private func deduplicateBodyCandidates(_ candidates: [MessageBodyCandidate]) -> [MessageBodyCandidate] {
        var seen = Set<String>()
        var unique: [MessageBodyCandidate] = []
        unique.reserveCapacity(candidates.count)

        for candidate in candidates {
            guard !candidate.body.isEmpty else { continue }
            if seen.contains(candidate.body) { continue }
            seen.insert(candidate.body)
            unique.append(candidate)
        }

        return unique
    }

    private func deduplicateMessagesPreservingOrder(_ messages: [TranscriptMessage]) -> [TranscriptMessage] {
        var seen = Set<String>()
        var unique: [TranscriptMessage] = []
        unique.reserveCapacity(messages.count)

        for message in messages {
            let key = messageDeduplicationFingerprint(message)
            if seen.contains(key) { continue }
            seen.insert(key)
            unique.append(message)
        }

        return unique
    }

    private func messageDeduplicationFingerprint(_ message: TranscriptMessage) -> String {
        let base = messageFingerprint(message)
        guard message.body == "[사진]", !message.imageFrames.isEmpty else {
            return base
        }

        // Consecutive image-only rows commonly share author and minute. Their
        // filtered AX frames distinguish them within this snapshot without
        // changing the stable fingerprint used by `watch` across snapshots.
        // %.0f instead of Int(...): AX can report non-finite frames (CGRect.null
        // is +inf), and Int(CGFloat.infinity) traps the whole process (observed
        // live as read dying with SIGTRAP on photo-bearing chats).
        let frames = message.imageFrames.map { frame in
            String(format: "%.0f:%.0f:%.0f:%.0f", frame.minX, frame.minY, frame.width, frame.height)
        }.joined(separator: ",")
        return "\(base)\u{1F}\(frames)"
    }

    private func shouldPromoteLinkTitle(for text: String) -> Bool {
        let lower = text.lowercased()
        guard lower.contains("http://") || lower.contains("https://") else { return false }
        return text.contains("...")
    }

    private func isURLOnlyText(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://")
    }

    private static let urlRegex = try! NSRegularExpression(pattern: #"https?://\S+"#)

    private func countURLTokens(in text: String) -> Int {
        let range = NSRange(text.startIndex..., in: text)
        return Self.urlRegex.numberOfMatches(in: text, range: range)
    }

    private func scoreBodyCandidate(_ text: String) -> Int {
        var score = min(text.count * 10, 500)
        if text.contains("\n") {
            score += 60
        }
        if text.contains(" ") {
            score += 40
        }
        let lower = text.lowercased()
        if lower.contains("http://") || lower.contains("https://") {
            score += 180
        }
        return score
    }

    private func deduplicateElements(_ elements: [UIElement]) -> [UIElement] {
        var unique: [UIElement] = []
        unique.reserveCapacity(elements.count)

        var buckets: [CFHashCode: [UIElement]] = [:]
        for element in elements {
            let hash = CFHash(element.axElement)
            let alreadySeen = buckets[hash]?.contains(where: { existing in
                CFEqual(existing.axElement, element.axElement)
            }) ?? false
            if alreadySeen {
                continue
            }
            buckets[hash, default: []].append(element)
            unique.append(element)
        }

        return unique
    }

    private func sortElementsByReadingOrder(_ elements: [UIElement]) -> [UIElement] {
        elements.sorted { lhs, rhs in
            let lhsY = lhs.frame?.minY ?? .greatestFiniteMagnitude
            let rhsY = rhs.frame?.minY ?? .greatestFiniteMagnitude
            if lhsY == rhsY {
                let lhsX = lhs.frame?.minX ?? .greatestFiniteMagnitude
                let rhsX = rhs.frame?.minX ?? .greatestFiniteMagnitude
                return lhsX < rhsX
            }
            return lhsY < rhsY
        }
    }
}

func messageFingerprint(_ message: TranscriptMessage) -> String {
    "\(message.author ?? "")\u{1F}\(message.timeRaw ?? "")\u{1F}\(message.body)"
}

private struct RowMetadata {
    let author: String?
    let timeRaw: String?
}

private struct MessageBodyCandidate {
    let body: String
    let frame: CGRect?
    var nativeBody: Int? = nil
}

private struct GroupTailStamp {
    let time: String
    let date: String?
    let source: String
}

private struct RowAnalysis {
    let bodyCandidate: MessageBodyCandidate?
    let explicitAuthor: String?
    let timeRaw: String?
    var side: MessageSide
    let rowFrame: CGRect?
    let imageFrames: [CGRect]
    let linkCount: Int
    let attachmentCount: Int
    let isSystemLikeRow: Bool
    let axHelpDate: String?
    var sideFailure: String? = nil
    var rightAligned = false
    var nativeSource: TranscriptNativeObservation.Source? = nil
    var attachmentFrame: CGRect? = nil
    var hasSynthesizableAttachment = false

    var imageCount: Int {
        imageFrames.count
    }

    var referenceFrame: CGRect? {
        bodyCandidate?.frame ?? imageFrames.first ?? attachmentFrame ?? rowFrame
    }
}

private enum MessageSide: String, Hashable {
    case left
    case right
    case unknown
}

private final class FrameCache {
    var parseCost: TranscriptParseCost?
    var observationSources: TranscriptObservationSources?
    var readEvidence: TranscriptReadEvidenceDiagnostics?
    var lastCollectedRow: AXUIElement?
    private var entries: [(element: AXUIElement, frame: CGRect?)] = []
    private var buckets: [CFHashCode: [Int]] = [:]

    func frame(of element: UIElement) -> CGRect? {
        let hash = CFHash(element.axElement)
        if let indices = buckets[hash] {
            for idx in indices {
                if CFEqual(entries[idx].element, element.axElement) {
                    return entries[idx].frame
                }
            }
        }
        let frame = element.frame
        let idx = entries.count
        entries.append((element: element.axElement, frame: frame))
        buckets[hash, default: []].append(idx)
        return frame
    }
}

/// Identity is valid only during this extraction. CFEqual proves duplicate
/// exposure without reading any AX attributes. Neither hashes nor ordinals
/// leave the process or participate in cross-read message identity.
private final class TranscriptObservationSources {
    private var elements: [AXUIElement] = []
    private var buckets: [CFHashCode: [Int]] = [:]

    func identity(of element: UIElement) -> Int {
        let hash = CFHash(element.axElement)
        if let indices = buckets[hash] {
            for index in indices where CFEqual(elements[index], element.axElement) { return index }
        }
        let index = elements.count
        elements.append(element.axElement)
        buckets[hash, default: []].append(index)
        return index
    }

    func matches(_ identity: Int?, _ element: AXUIElement?) -> Bool {
        guard let identity, elements.indices.contains(identity), let element else { return false }
        return CFEqual(elements[identity], element)
    }

    func readIdentifier(_ identity: Int) -> TranscriptReadEvidenceDiagnostics.IdentifierSample {
        guard elements.indices.contains(identity) else { return .failed }
        do {
            let value: AnyObject = try UIElement(elements[identity]).attribute(kAXIdentifierAttribute)
            return TranscriptReadEvidenceDiagnostics.identifierSample(value)
        } catch AccessibilityError.axError(let error) {
            return TranscriptReadEvidenceDiagnostics.identifierError(error)
        } catch {
            return .failed
        }
    }
}


/// Numeric-only diagnostic ownership for one extractMessages call. Row slices
/// aggregate all attempted row-parser passes, including discarded retries.
/// Flat fallback has its own elapsed slice; its metadata re-analysis is not
/// included in these row slices. No timing controls a read or a proof decision.
private final class TranscriptParseCost {
    enum Slice: Int, CaseIterable {
        case parse, rows, structure, backfill, rich, staticMetadata, buttons
        case bodyLinks, rowFinalize, messageFinalize, fallback
    }
    enum Count: Int, CaseIterable {
        case passes, initial, freshSparse, heldSparse, attribution, rows, containers
        case backfillCalls, deepBackfills, requestedRoles, staticTexts, buttons
        case textAreas, images, links, fallbackCalls
    }
    private var durations = Array(repeating: UInt64(0), count: Slice.allCases.count)
    private var counts = Array(repeating: UInt64(0), count: Count.allCases.count)
    private let now: () -> UInt64
    private var emitted = false

    init(now: @escaping () -> UInt64 = { DispatchTime.now().uptimeNanoseconds }) { self.now = now }
    func mark() -> UInt64 { now() }
    func end(_ slice: Slice, _ started: UInt64?) {
        guard let started else { return }
        let finished = now()
        let elapsed = finished >= started ? finished - started : 0
        let cap: UInt64 = 1_000_000_000_000
        durations[slice.rawValue] = min(cap, durations[slice.rawValue] + min(cap, elapsed))
    }
    func add(_ field: Count, _ value: Int = 1) {
        counts[field.rawValue] = min(100_000, counts[field.rawValue] + UInt64(min(100_000, max(0, value))))
    }
    func line(selectedPass: Int) -> String {
        var clipped = false
        func bounded(_ value: UInt64) -> String {
            if value > 99_999 { clipped = true }
            return String(min(value, 99_999))
        }
        let millis = (["1"] + durations.map { bounded($0 / 1_000_000) }).joined(separator: "/")
        let numbers = (["1"] + counts.map { bounded($0) }).joined(separator: "/")
        // parse includes rows/messageFinalize; row substeps are nested in rows.
        // Only parse and flat fallback are disjoint and form this total.
        let totalNanos = durations[Slice.parse.rawValue] + durations[Slice.fallback.rawValue]
        if totalNanos > 999_999_000_000 { clipped = true }
        let total = Double(min(totalNanos, 999_999_000_000)) / 1_000_000_000
        let pass = (0...6).contains(selectedPass) ? selectedPass : 0
        return "[kmsg] parse-cost total=\(String(format: "%.3f", total)) status=done schema=1 selected=\(pass) ms=\(millis) counts=\(numbers) clip=\(clipped ? 1 : 0)"
    }
    func emit(selectedPass: Int, write: ((String) -> Void)? = nil) {
        guard !emitted else { return }
        emitted = true
        let summary = line(selectedPass: selectedPass)
        if let write { write(summary) }
        else { try? FileHandle.standardError.write(contentsOf: Data((summary + "\n").utf8)) }
    }
}
