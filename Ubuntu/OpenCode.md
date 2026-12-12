# OpenCode in AI Command Center

The Ubuntu and macOS clients use the existing Computer Together controller on Ubuntu. Job Manager owns the queue and checks the independent review before starting the next approved write. The Mac app uses the existing trusted SSH alias `ubuntu-cable` and sends only the text shown in the preview. Provider keys stay on Ubuntu.

## Build and check

For a fresh Ubuntu install, run `Ubuntu/build.sh` with Swift available, then `Ubuntu/install.sh` as the desktop user. The installer refuses to overwrite an existing installation. The desktop requires Python 3.11 or newer with GTK 3 and WebKit2 4.1 bindings. Offline dictation is optional. After building, run `python3 -B -m unittest discover -s Ubuntu`. The OpenCode tests use fixtures and do not require an account.

On Apple Silicon, run `bash build.sh` with the Swift command line tools. Open a card and select OpenCode in the chat’s Mode menu. The preview includes the current instruction, the initial task, recent work and review comments. New text-only cards can begin in a website chat. Save the website answer in the card before switching to a local assistant. The exact preview is sent when confirmed. Refreshing the model list or previewing a task does not start a job. The Mac SSH account must have the Ubuntu client installed in its standard user directory and the controller must be running.

## Choosing models

In a local chat, the model menu uses the installed Codex or Claude Code CLI. Opening the desktop refreshes model metadata and the client checks again every five minutes. Picking an exact version pins that version in the card. The Sonnet automatic setting follows the CLI alias.

In OpenCode, choose the engineer and the independent Claude reviewer in the card. The automatic reviewer uses the controller's existing pair. The preview shows both IDs before confirmation. Android and Mac obtain the available OpenCode models from the Ubuntu controller. Older controllers advertise fixed pairs. If a selected model becomes unavailable, choose another model and preview again.

## Approval and results

Check the whole prompt, project, model pair and publication destination. A write may publish a branch even with a negative review. Publication never implies acceptance or merge. The separate Jev option allows Chief to send the displayed task to TypeSafe once for advice. Charges may apply.

A missing reply does not authorize another attempt. Refresh the original job. Review the verdict, commit, tree and session reports. For a sequence, approve each step separately and select its predecessor. Only chain tasks on a controller with strict verdict parsing. Cancel unconfirmed sequence drafts before downgrading the controller.
