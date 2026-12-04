import Foundation

// Runs actual jobs in a disposable directory. Only pass public synthetic inputs.
@main
struct LiveReview {
    @MainActor static func main() async {
        do {
            guard CommandLine.arguments.count == 2,
                  ["replay","rounds","board","conflict","cancel","write","codex","claude"].contains(CommandLine.arguments[1]) else {
                throw BuroError("Expected board, rounds, replay, conflict, cancel, write, codex or claude")
            }
            if ["board","rounds"].contains(CommandLine.arguments[1]) { try await board() }
            else { try test() }
        }
        catch { print("FAIL",error.localizedDescription); exit(1) }
    }

    @MainActor static func board() async throws {
        let root = URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
        let store = Workspace(directory:root.appendingPathComponent("board-" + UUID().uuidString),seed:false)
        var project = Project(name:"Clamp Lab",folder:root.path)
        for engine in [Engine.codex,.claude] {
            project.areas[0].setApprovalPolicy(.never,for:engine)
        }
        store.change { $0.projects = [project] }
        let agents = Agents()
        for (mode,input) in [(TeamMode.parallel,"prompt"),(.sequence,"verdicts"),(.rounds,"prompt")] {
            if CommandLine.arguments[1] == "rounds" && mode != .rounds { continue }
            var card = Card(project:project.id,area:project.areas[0].id,title:"Clamp · " + input)
            card.engine = .claude
            card.setFileAccess(.readOnly,for:.claude)
            card.setFileAccess(.readOnly,for:.codex)
            card.setModel("sonnet",for:.claude)
            card.team = mode
            card.rounds = 2
            store.change { $0.cards.append(card) }
            let command = try String(contentsOf:root.appendingPathComponent(input),encoding:.utf8)
            print("BOARD",mode,card.id)
            agents.launch(card,command:command,writing:false,store:store)
            for _ in 0..<1800 where agents.busy { try await Task.sleep(nanoseconds:100_000_000) }
            guard !agents.busy else { agents.stopAll(); throw BuroError("Timeout") }
            let entries = store.board.cards.first { $0.id == card.id }!.activity
            let replies = entries.filter { [Engine.codex.rawValue, Engine.claude.rawValue].contains($0.label) }
            for e in replies { print("REPLY",e.label,Data(e.text.utf8).base64EncodedString()) }
            let valid = mode == .rounds
                ? replies.count == 1 && replies[0].role == "Итог"
                : Set(replies.map(\.label)).count == 2
            guard valid, !entries.contains(where:{$0.label == "Ошибка запуска"}) else {
                throw BuroError(entries.last?.text ?? "No replies")
            }
            if mode == .sequence {
                guard replies[0].label == Engine.claude.rawValue,
                      entries.compactMap(\.sentPrompt).last?.contains(replies[0].text) == true else {
                    throw BuroError("Handoff not verified")
                }
                print("PASS exact handoff")
            }
            print("PASS",mode)
        }
        print("STORE",store.file.deletingLastPathComponent().lastPathComponent)
    }

    static func test() throws {
        let root = FileManager.default.currentDirectoryPath
        let mode = CommandLine.arguments[1]
        if mode == "replay" {
            let lines = FileHandle.standardInput.readDataToEndOfFile().split(separator:10).map { Data($0) }
            let expected: Set<String> = ["project-scout","research-analyst","fact-checker","code-builder"]
            func accepts(_ input: [Data]) -> Bool {
                var output = AgentOutput()
                output.review = NativeReview()
                for line in input { _ = output.consume(line,engine:.claude) }
                return (try? output.review!.receipt(expected)) != nil
            }
            guard accepts(lines), !accepts(Array(lines.dropLast())),
                  !accepts(lines + [Data("{".utf8)]),
                  let index = lines.firstIndex(where:{
                      ((try? JSONSerialization.jsonObject(with:$0)) as? [String:Any])?["subtype"] as? String == "task_notification"
                  }) else { throw BuroError("Replay failed") }
            guard let initLine = lines.first(where:{
                ((try? JSONSerialization.jsonObject(with:$0)) as? [String:Any])?["subtype"] as? String == "init"
            }) else { throw BuroError("No initialization") }
            var repeatInit = lines
            repeatInit.insert(initLine,at:index)
            guard accepts(repeatInit) else { throw BuroError("Same-session init rejected") }
            repeatInit[index] = Data(#"{"type":"system","subtype":"init","session_id":"wrong"}"#.utf8)
            guard !accepts(repeatInit) else { throw BuroError("Session change accepted") }
            var duplicate = lines
            duplicate.insert(lines[index],at:index)
            guard !accepts(duplicate) else { throw BuroError("Duplicate accepted") }
            for key in ["task_id","session_id","tool_use_id","run_id","status","summary"] {
                var modified = lines
                var event = try JSONSerialization.jsonObject(with:lines[index]) as! [String:Any]
                event[key] = key == "summary" ? "" : "incorrect"
                modified[index] = try JSONSerialization.data(withJSONObject:event)
                guard !accepts(modified) else { throw BuroError("Invalid " + key) }
            }
            print("PASS real trace, same-session init and 10 rejection cases")
            return
        }
        if mode == "conflict" {
            let file = URL(fileURLWithPath:root).appendingPathComponent(UUID().uuidString)
            try Data("base\n".utf8).write(to:file,options:.withoutOverwriting)
            defer { try? FileManager.default.removeItem(at:file) }
            let edits = try StagedEdits(root:root)
            defer { edits.discard() }
            let scope = try edits.scope(including:StageFiles(paths:[file.path],folder:root))
            try Data("proposal\n".utf8).write(to:URL(fileURLWithPath:scope.paths[0]))
            try Data("external\n".utf8).write(to:file)
            do { try edits.apply(edits.changes()); throw BuroError("Missed conflict") }
            catch is StagedEdits.Conflict {
                guard try String(contentsOf:file,encoding:.utf8) == "external\n" else { throw BuroError("Lost edit") }
                print("PASS conflict preserved external edit")
            }
            return
        }
        let engine: Engine = mode == "claude" ? .claude : .codex
        let prompt = String(decoding:FileHandle.standardInput.readDataToEndOfFile(),as:UTF8.self)
        let writing = mode == "write"
        let files = writing ? try StageFiles(paths:["bounds.py"],folder:root) : nil
        let job = Job(model:engine == .claude ? "sonnet" : nil,stageFiles:files)
        job.reviewCommand = prompt
        DispatchQueue.global().asyncAfter(deadline:.now()+120) { job.cancel() }
        var interrupted = false
        do {
            let answer = try job.run(engine:engine,cwd:root,prompt:prompt,writing:writing) { _ in
                if mode == "cancel" { interrupted = true; job.cancel() }
            }
            guard mode != "cancel" else { throw BuroError("Cancellation failed") }
            print("ANSWER",Data(answer.utf8).base64EncodedString())
        } catch is CancellationError where interrupted {
            print("PASS cancelled during live job")
        }
    }
}
