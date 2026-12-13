# OpenCode in AI Command Center

The Ubuntu and macOS clients use the existing Computer Together controller on Ubuntu. Job Manager owns the queue and checks the independent review before starting the next approved write. The Mac app uses the existing trusted SSH alias `ubuntu-cable` and sends only the text shown in the preview. Provider keys stay on Ubuntu.

## Development projects

The Ubuntu desktop reads the Computer Together registry at `~/.config/dev-mcp/projects.toml`. A project needs a local Git checkout, a GitHub `repo` and a `default_branch`. After changing the registry, reload the controller when idle and reopen the desktop. The Ubuntu tile «Разработка» opens project search, including boards with no cards. The sidebar direction filters the current board. Optional `project_labels` in the Ubuntu `sources.json` map project identifiers to local display names.

Mac and Android get the OpenCode list from Ubuntu. Confirm the repository and base branch in the write preview. The controller checks readiness before dispatch. Removing a board keeps the Git repository and registry intact. Issue import remains limited to the configured sources.

## Working in the Ubuntu card

- **Режимы и модели** — select the mode, engineer, reviewer and optional predecessor. The collapsed line shows the selection. «Шаблоны» inserts a saved phrase into the draft. «Проверить перед запуском» opens the preview.
- The preview asks each role for a short Russian explanation where its output format allows one. If the task itself uses the available byte budget, the task takes priority. Optional local notes in the app data directory at report-notes.ru.json map the SHA-256 of a trimmed UTF-8 report to a Russian explanation of up to 500 characters. They are for display only. Open the report to see the original.

- **Чат** — follow active roles and read the reports already returned by Job Manager. Expand a shortened entry to see the original. The verdict comes from the receipt, not the text of a report. «Сведения о задании» contains IDs, models and the receipt. «Продолжить правки в этом чате» prepares a draft based on the last eligible accepted write. Starting it still requires confirmation.
- **Файлы, проверки и GitHub** — expand this section on a completed write. The client matches the GitHub commit tree against the saved review. CI is displayed separately for that exact SHA. Click a line number to draft a comment. A failing check can prepare a draft using its name and a limited excerpt from a failure annotation. Neither action submits the draft.
- **Предложить изменения на GitHub** — appears below the files when the branch head still matches the reviewed commit and the verdict is not BLOCK. It opens a PR to the registered default branch with `gh api`, or shows the existing PR. It never merges. GitHub CLI needs write access to the repository. No PR is needed to continue the conversation.
- **Задание** — prepare a plan, check the project revision and explicitly approve it. A saved draft blocks OpenCode writes until approval or removal. Approved text accompanies subsequent messages. For writes, the client checks the selected base before submission and confirmation. A base branch can still move in the interval before execution. Only Job Manager's native accepted predecessor selects an exact prior commit for execution.
- **@** at the start of a word in the development composer opens a tracked-file picker. The same action is available in «Задание». Pick a UTF-8 text file and a line range. Check the selected content before sending it. The picker excludes hidden paths, symlinks, submodules, large files and common credential patterns. These filters cannot identify every secret. Project files come from GitHub at a fixed revision. Local uncommitted changes are excluded.
- **История** — prepare a separate draft from a write receipt. A matching ACCEPT with an available next step uses Job Manager's existing chain. Other receipts offer a read-only draft about the current project. Review the action, destination and prompt before confirming.
- **Файл** — view available GitHub Actions artifacts for the reviewed SHA. PNG files are read in memory, without extracting or running a project. The viewer accepts same-repository artifacts up to 8 MiB, showing up to eight images within 6 MiB. Compare two files in a single artifact. Repositories need to produce their own screenshots.

The desktop requires authenticated GitHub CLI read access for these actions. Missing checks or unavailable screenshots remain unknown. The first 100 changed files and a bounded subset of patches are shown. GitHub retains the full changes.

## Development on Mac and Android

Update the Ubuntu client first. Use «Разработка» in the OpenCode panel on Mac or in the card header on Android. Type `@` into an empty message to select a file directly. Select the repository and access mode before checking a plan or inserting lines. A new request includes the selected text and its source revision. The preview shows the byte limit including plan and history. The legacy limit is 6,000 bytes. With an updated controller, the client can use up to 16,000 UTF-8 bytes. Long history can be shortened. Check the full request before sending.

The Mac client stores the plan in its own card. «Показать также результаты с Ubuntu» looks up the shared card ID over SSH. Android uses the paired Ubuntu desktop and stores the plan on that desktop. A change to the plan invalidates the previous preview. File and review lookups use Ubuntu's registered repositories. No GitHub credentials are copied to the phone.

Open a completed revision to review files, see CI or compare screenshots. A continuation creates a new draft. Choose write access to use an eligible ACCEPT as the starting point. Check the preview and confirm explicitly. A read-only draft references the older commit while examining the current project.

## Build and check

For a fresh Ubuntu install, run `Ubuntu/build.sh` with Swift available, then `Ubuntu/install.sh` as the desktop user. The installer refuses to overwrite an existing installation. The desktop requires Python 3.11 or newer with GTK 3 and WebKit2 4.1 bindings. Offline dictation is optional. After building, run `python3 -B -m unittest discover -s Ubuntu`. The OpenCode tests use fixtures and do not require an account.

Run `xvfb-run -a python3 -B Tests/ubuntu-mode-menu.py` to check the four goals on the embedded WebKit page without starting a job. In the card, choose «Код». The access selector remains visible when «Режимы и модели» is closed. Expand the menu and switch cards to check that the choice persists.

On Apple Silicon, run `bash build.sh` with the Swift command line tools. Open a card and select OpenCode in the chat’s Mode menu. The preview includes the current instruction, the initial task, recent work and review comments. New text-only cards can begin in a website chat. Save the website answer in the card before switching to a local assistant. The exact preview is sent when confirmed. Refreshing the model list or previewing a task does not start a job. The Mac SSH account must have the Ubuntu client installed in its standard user directory and the controller must be running.

## Choosing models

In a local chat, the model menu uses the installed Codex or Claude Code CLI. Opening the desktop refreshes model metadata and the client checks again every five minutes. Picking an exact version pins that version in the card. The Sonnet automatic setting follows the CLI alias.

In OpenCode, choose the engineer and the independent Claude reviewer in the card. The automatic reviewer uses the controller's existing pair. The preview shows both IDs before confirmation. Android and Mac obtain the available OpenCode models from the Ubuntu controller. Older controllers advertise fixed pairs. If a selected model becomes unavailable, choose another model and preview again.

## Input size and optional Anthropic limit

Update Computer Together first, then the Ubuntu desktop and the remote clients. The controls follow the current controller summary. Missing capabilities keep the 6,000 byte limit and hide the budget field.

Leave «Максимум вызовов Anthropic» blank to keep the usual controller policy. Enter a positive integer no greater than the advertised ceiling to limit only this job. The ceiling counts all Anthropic authorizations, including title and compaction requests. Previous estimates count primary calls only. A low ceiling can stop a review before it finishes. This is a request count, not a spending limit in currency. Review any partial results before authorizing a separate continuation. If the controller no longer supports an approved custom limit, the client refuses submission or confirmation.

### Check previews without submitting a job

1. Select the same project in each client. Open a read-only preview and leave the call field empty. On an older controller, expect no extra field and a 6,000 byte limit. Check the advertised size before adding a long excerpt.
2. With the new controller, try a short note and a 4,000-letter Cyrillic note separately. Four thousand copies of the Cyrillic letter «я» use 8,000 UTF-8 bytes before history. Check the end of the note in the preview. If necessary remove unrelated attachments from the test card.
3. On a controller advertising 12, try 0, 13 and a fractional number. None is a valid cap. Clear the field to retain the server default. Do not select 12 to mean “default”, because an explicit cap counts auxiliary requests as well.
4. Switch to a write preview. Verify both the publication destination and the separate spending consent. Close the preview without submitting. No new job or branch should appear.

## Approval and results

Check the whole prompt, project, model pair and publication destination. A write may publish a branch even with a negative review. Publication never implies acceptance or merge. The separate Jev option allows Chief to send the displayed task to TypeSafe once for advice. Charges may apply.

A missing reply does not authorize another attempt. Refresh the original job. Review the verdict, commit, tree and session reports. For a sequence, approve each step separately and select its predecessor. Only chain tasks on a controller with strict verdict parsing. Cancel unconfirmed sequence drafts before downgrading the controller.
