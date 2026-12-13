/// Перевод интерфейса на английский. Строка номер N соответствует ключу номер N в `buroKeys`.
let translationsEN: [String:String] = buroTranslations(#"""
Confirmation required
Requests: %d
The current run uses “%@”.
The “%@” mode takes effect on the next run. Stopping returns the request to the draft.
Decline
Allow until the run ends
Allow once
On request
Confirm for me
Block requests
Read only
Working folder
Parallel writes by file
Full access
Choose an agent file .
. Files with the former .buroagent extension are read too.
Open
The file holds every agent setting, including your guidance and prompt texts. Share it only with people you trust.
Export
Import agent
The agent joins the catalogue and the “%@” project. No run is started.
Cancel
Add agent
Assignee
Assignee name
Area
For example, development
Profile colour
Tile colour #%06X
 · File from version 
Codex and Claude work
Default engine
The file sets no mode: “%@” applies.
Round limit: %d
Assignee in reviewer mode: 
Models and confirmations
Effort: 
Auto
model not verified
Confirmations: 
 · in the file “%@”
Accept “%@” from the file
Without this choice automatic confirmation becomes “%@”. Blocked requests carry over as they are.
Replacements made while reading the file
Guidance and prompts
Texts are shown verbatim, variables like {{history}} are not substituted.
custom
default
The template defines the assignment the CLI receives. Read it in full.
Profile: support
Profile: development
Profile: marketing
Profile: custom
The %@ limit is used up.
Could not open the image
Agent
The file is unreadable: a JSON object of the “%@” format is expected.
The file has no format field.
The file has a different format: format = “%@”, “%@” is required.
The file has no version field.
Format version %d is not supported: the app reads version %d.
The file has no agent object.
The agent.name field is required and cannot be empty.
The agent.agent field is required and cannot be empty.
The agent.kind field is required.
Invalid value in agent.kind: “%@”. Available: 
The agent.prompts.%@ field must be a string.
The prompts.rules key is skipped: agent guidance is carried by the rules field.
The prompt key “%@” is skipped: the app does not know it.
The portrait “%@” is unknown: styling by role type is kept.
The agent.tileRGB field is outside 0…16777215: %d.
Invalid engine in agent.modelDefaults: “%@”. Available: 
The agent.modelDefaults.%@ field must be an object.
The agent.modelDefaults.%@.model field cannot be empty.
Invalid value in agent.modelDefaults.%@.effort: “%@”.
Invalid value in agent.team: “%@”. Available: 
The agent.rounds field is outside %d…%d: %d.
Invalid engine in agent.approvalPolicies: “%@”. Available: 
Invalid value in agent.approvalPolicies.%@. Available: 
Confirmations for %@: “%@” in the file → “%@”.
The agent.%@ field is skipped: the app does not know it.
The agent file is larger than %d KiB (%d bytes) and is not read.
The %@ field must be a string.
Invalid value in %@: “%@”. Available: 
The %@ field must be an integer.
The %@ field must be an object.
Model %@ “%@” is not verified: the model catalogue is unavailable.
Model %@ “%@” is unavailable: “CLI default” selected instead.
Effort %@ “%@” is unavailable for the chosen model: reset to “Auto”.
Install the %@ CLI, then start the run again.
ChatGPT sign-in is required. Open Terminal and run codex login.
A Claude subscription sign-in is required. Open Terminal and run claude auth login.
The Claude Code limit is used up.
Claude Code finished with an error.
Tool · 
Preparing the result
Claude Code session opened
Codex finished with an error.
Running a command
Changing files
Working on the task
Codex session opened
Claude Code did not enable “Confirm for me”. Check that Auto is available for the chosen model and account.
Claude Code did not confirm the automatic mode.
Claude Code asked for a new sign-in. Press “Sign in to Claude Code” in the board menu or the card and repeat the request.
%@ finished without a result (code %d).
Document
Image
Finish the active runs?
Assignees are still working in AI - Command Center.
Keep working
Stop and quit
New task
Add project…
Coordinator…
Release history
You
Me
Write the first request for this task.
To the latest messages
Brief
Work with the agent
Reviewer
As the agent
Add an agent to the project so the task can be handed over.
Task title
Save
Rename
Hand over
Stage
Open in Finder
Task stage
Related tasks · 
Card section
Mark as reviewed
Read aloud / stop
To the knowledge base
The assignee’s result will appear here.
No runs yet.
Time spent on this entry
Request text
The agent is waiting for an answer in the chat
Model
Models
Run settings
Backup assignee
When the scores are equal or neither service reports data.
Task assignee
Run mode
Round limit: 
Attaching files…
Sign in to Claude Code
Stop
Start the task
Carry out the task
Analyse the task
Reply
Send
To this task’s message queue
Send the request
Guidance for the “%@” area
Approve
Leave the rule and the conditions under which it may apply to other tasks.
Access · 
Access
The working folder starts the assignee as soon as the folder is free. Parallel writes plan individual files first. Full access allows commands with the current user’s rights.
Confirmations for the next run
Confirmations
As the agent · 
The confirmation policy for the next manual run in this chat.
Saved for a manual run of a single assignee, automatic choice, or execution before review.
The agent returned neither a finished brief nor a question about it. You can repeat the request.
Could not save the hand-over.
Choose another project agent and state the request.
Wait until the current run in the card finishes.
From 
Hand over the task
To whom
Choose an agent
Request
Hand over and start
No effort
Minimal
Low
Medium
High
Very high
Maximum
Ultra
CLI default
Effort
Ultra · with delegation
Reasoning level for %@
%@ effort
Default
Another model…
Model for %@
%@ model
Model identifier
Apply
Enter the identifier of a model available in your CLI.
Session
Week
Reset 
Could not open the channel to the agent.
App Server rejected the Codex request.
App Server did not open the Codex session.
Codex did not apply the chosen confirmation mode. Check the restrictions in the Codex settings.
Codex did not confirm the exact write boundaries before starting work.
Codex did not apply the chosen access level. Check the restrictions in the Codex settings.
The Codex session was interrupted before a reply arrived.
The agent returned an empty reply.
Folder  
Network access
Terminal input
Command execution
File changes
Requested folder for writing  
Additional rights
App Server exited before a reply arrived.
Could not connect the input microphone. Check the macOS sound settings.
The registry has no valid link to the Codex chat
The Codex run history is temporarily unavailable
The Codex history has no record of this run
Codex did not confirm that the run finished
The Codex history holds no valid finish time
Coordinator
Checked %@
Check again
Close
Project
All projects
Section
Current tasks
Release log
Stop the run?
“%@”. The request will be saved as a draft; writing is released once the process stops.
Checking runs and assignments…
No runs or blocks
Waiting to start
In progress
Awaiting answer
Processes from earlier runs
Process group %d
Waiting for the process that still holds writing to finish.
Status not confirmed
The card is queued without a planned run
Stopping…
Remove from the queue
Stop…
Start time
Waiting time
Active
Can be released
Write in Finder
Release the assignment
Verified %@
Write resources (%d)
No released assignments yet
Resumed %@
Waiting to write · 
Tasks are running
There are unreviewed results
Internal tasks · 
Ticket triage · 
 · No. 
In review
Task board
Add project
Choose a task on the board
Its conversation opens here.
The agent joined the “%@” project.
Got it
Statistics
Project statistics
PROJECTS
Choose a project
IN THE PROJECT
All tasks
AGENTS
No agents yet
Project folder
In the current project
Drag onto the current project’s board
Agent settings…
Add to the current project
Export…
Project folder in Finder
Projects and board filters
Agents: %d   /   Tasks: %d
Awaiting answer %d
Settings…
Project background…
Show the “Done” column
Fold columns without tasks
New workspace
Import agent…
Add from the catalogue
Phone access…
Sign in to Claude Code…
Registry cards read: %d
Import an agent
Import an agent from a file .
Reset the filter
Find a task
Import
Awaiting triage: %d
Clear the waiting list
Reading the export…
Awaiting answer · %d
No starred tasks
Starred tasks
An agent work stage in AI - Command Center
Fold the “%@” column
, tasks: %d
, unreviewed results: %d
. Fold the column
Add a task
No tasks
. Unfold the column
. The column is folded. Unfold
The settings of agent “%@ · %@” were exported to a file.
Could not export the agent. 
The agent file was not read. 
%@ · Tickets read: %d
 · Outside the reply queue: %d
. Skipped: %d. %@
State the correct spelling of the term.
“%@” is already assigned to the spelling “%@”.
The dictionary already holds %d entries. Delete one to add another.
File not found
Open “
” in the viewer
Open 
Open in the viewer
Reveal in Finder
Open in an app
Copy the path
Remove 
Could not accept the file.
Drag a file from Finder.
Could not read the dragged image.
Could not read the attachment.
Drag files in or paste into the text with ⌘V
Choose files…
Documents
Open the viewer
Page through every task document in a separate window
No documents yet.
 of 
 (⌥ with an arrow)
Previous document
Next document
Actual size
Fit the window
Could not show “%@”.
The file “%@” was not found.
Open it in an app with the button at the top right.
Choose a file: 
The agent is already deleted.
Card not found.
Could not save the card.
New project
Add
Choose the project folder…
Project name
Agent settings
Avatar
For example, support
Profile
Support
Development
Marketing
Custom
Tile colour
Default confirmations for chats
Default models
Does the work
Writes the review
Once the conclusions match, the final answer appears in the card.
The owner’s knowledge and guidance
Both assignees receive this guidance when a task in this area starts.
Task
Task name
Remove from the task
Saving…
Create the task
Create and start
Create the task and hand it to the assignee at once
Import
Link to a ticket or list export
Choose a JSON file…
Analyse with the agent settings
Every ticket appears on the board as its own card. A repeat import updates the conversation.
Dictation in the chosen language is currently unavailable in macOS.
Allow speech recognition for AI - Command Center in System Settings.
Choose an input microphone in the macOS sound settings.
%@ left
Copy to the clipboard
Copied
Message about the task
Task brief
Port %d is unavailable.
The workspace is not open yet.
Port %d is being released…
Port %d is busy or closed. 
Phone access
Connection method
Over the internet
Over Wi-Fi
Done
Open the board for the phone
QR code with the link for the phone
Link for the phone
Copy
Check on the Mac
Change the access code
Earlier phones will need a new link.
The Mac is not connected to Wi-Fi or Ethernet. The phone needs an address in the same network.
Port
How to install on Android
The link works only inside the home network and only with this code. Traffic inside the network is unencrypted, so do not expose the port to the internet.
Connect the Mac and the phone to the same Wi-Fi network.
Point the phone camera at the QR code and open the link in Chrome.
In Chrome tap “⋮” and choose “Add to Home screen” — an “AI - Command Center” icon appears.
Open tasks from the icon: the access code is stored in the browser, no repeat scan is needed.
Paste the one-time Mac registration code from the server console.
One-time code
Register the Mac
Access over the internet
The Mac is online
Connecting to the server…
Disconnected
Close access for this phone?
Close access
Connect Android
Android connection QR code
Open the QR scanner in the Android app. Compare the fingerprint on the phone and the Mac, then confirm the phone.
Copy the link
Connected
A new connection is required
Awaiting confirmation
The fingerprint matches
Revoke
assignment
The assignment belongs to another instance or computer
The AI - Command Center process is active · PID %d
Could not check the process · PID %d
A process from an earlier run is still working
The AI - Command Center process and its earlier runs have finished
An external assignment needs the owner’s confirmation. The registry states no run
The registry states no assignee chat
Codex confirms an active run
The history does not confirm that the run named in the registry finished
The registry entry is newer than the finished Codex run
finished
was interrupted or finished with an error
The Codex history confirmed that the run %@
Bright
Medium
Quiet
Personal image
Standard background
Slate
Midnight
Graphite
Pine
Indigo
Basalt
Coal
Sea
Smoke
Plum
Mist
Ice
Paper
Pearl
Mint
Sky
Pebble
Powder
Silver
Linen
Sand
Wheat
Coffee
Caramel
Clay
Parchment
Terracotta
Kraft
Straw
Cocoa
This file could not be opened as an image.
Could not save the project background.
A personal board backdrop makes the active project obvious at a glance. Ready-made variants are grouped by appearance theme, and a personal image can be any file.
Choose an image…
Replace the image…
Reset the background
Saturation
Add a project first.
Project background
Every project has its own board backdrop: a ready-made variant for the appearance theme or a personal image.
Set up the background…
Fill in the “
” section.
To hand a task over, keep {{command}} in the template and {{previous}} in the reply and review hand-over.
Save error
Prompt editor
View
Editing
Request for the card
There are unsaved edits
Saved
Save the prompts
Close the editor and discard the unsaved changes?
Discard and close
Keep editing
Card fields: {{project}}, {{area}}, {{agent}}, {{rules}}, {{mode}}, {{reference}}, {{title}}, {{detail}}, {{history}}, {{command}}, {{documents}}
Hand-over fields: {{engine}}, {{author}}, {{previous}}, {{round}}, {{limit}}
CLI reply format
Restore the profile text
Discuss with Codex
You can ask how the guidance works or ask to change it.
Suggested wording
To the editor
Codex is preparing a reply
Stop
Question or edit
Question or edit…
Sample task
Card
with file changes
read only
First request%@ · %@
The requests sent at every step are available in the card history.
One assignee
Automatic choice by limits
In parallel
One after another
Assignee and reviewer
Several rounds
Both receive the same brief independently
 works · 
 reviews
 checks the reply
Up to %d rounds · one final answer
Agent guidance
Task template
Joint run
Ticket import
Reply hand-over
Agreement across rounds
Review of the work
Analysis mode
Editor assistant
Go ahead
Deploy it
Show the result
State the text of the ready message.
The “%@” button already exists. Change the label or the text.
The list already holds %d messages. Delete one to add another.
Version %@ · build %@
Release history…
Open build
Version unknown
Release history is unavailable
Awaiting release
Paste the one-time code from the server console.
The server did not confirm the connection.
The registration code has expired or was already used.
The server rejected the Mac registration.
The server returned error %d.
Could not read the Mac registration from the Keychain.
Could not save the registration in the Keychain (%d).
Delete the agent “%@”?
The “%@” profile will be removed from the project together with its settings and prompts.
Tasks to hand over: %d. Their stages, history and results are kept.
Add an agent that the tasks can be handed over to first.
Hand the tasks over
Wait until the active runs finish.
Delete the agent
The agent returned no definite check result. You can repeat the request.
Still to clarify
Timer stopped at 
Current run: 
 · task total: 
Time of the last decision: 
%ds
%d min
%d h
%d h %d min
Tokens in this session: 
Tokens 
 · total 
Time 
Paused 
Running 
Could not allocate a separate process group for the run.
Could not read the details of earlier runs
The record of an earlier run’s process is damaged
Could not check an earlier run’s process · PID %d
Could not read the record of an earlier run’s process
Applying · 
Preparing edits · 
Checks · 
Execution · 
Review · 
Step %d/2 · 
Full access selected.
Additional files need access to the working folder.
Isolation is unavailable. 
The plan could not be read.
The work boundaries require the folder queue.
Project triage queue
Checking the state of the earlier run
The card was removed from the queue through “Coordinator”.
The write permission is waiting for an earlier run’s process to finish.
The request needs full file access. The task “%@” is writing right now.
The task “%@” works with full access. Writing is busy for now.
The requested path “%@” is held by the task “%@”.
File editing is disabled in the agent settings.
Add a developer to the project so the brief can be handed over.
The project has several developers. Choose the recipient through “Hand over”.
Loading the ticket material…
Could not prepare the ticket material. 
Comparing the Codex and Claude Code limits…
The Codex and Claude Code limits are used up. Repeat the request after the reset.
Refining the check plan…
Planning writes · read only
The assignee returned an empty question.
Could not refine the plan of shared checks. The source changes are saved.
Folder queue · 
Could not save the stage plan.
Applying
Checks
Writing
 · folder queue · 
Queued · 
A circular task dependency. Check the plan dependencies.
Dependency card %@ not found.
The dependency “%@” has no successful result. The request is saved as a draft.
the result of the task “%@”
an earlier run’s process to finish
 · the working folder is busy
%@ · waiting for the task “%@”
Continuing the edits needs an exact file list. 
The prepared edits are unavailable.
Applying the edits
Could not save the assignment.
A repeat conflict in “%@”.
Preparing the final answer
Stage files
connecting
After a limit is used up the result of the command already started must be checked before continuing.
Awaiting the limit · 
Awaiting the limit · the available assignees have used up their limits
The assignee returned an empty stage result.
Could not refine the edited files. 
Could not continue with the former write boundaries. 
Prepared files: %@
The run was stopped by the user. Replies received: %d.
The brief is saved. The recipient is unavailable. Choose a developer through “Hand over”.
Attachment · 
Question
Open the image at full size
Reveal in Finder — 
A conflict remains in “%@”.
The file changed while “%@” was being applied.
The file has already changed.
 Check the files after the incomplete rollback: 
Could not read “%@”.
A regular file was expected at “%@”.
The path to “%@” changed.
A create, delete or format conflict in “%@”.
Git could not merge “%@”.
tokens
minutes
token spend
time worked
all projects
project
No project
No measurements yet
Token spend and time appear after runs: Codex and Claude Code report tokens when they finish, and the task timer counts the time.
Nothing matched the filters
Widen the date range or clear the project, service and model filter.
Statistics across all projects
Measure
Service
Codex and Claude
All models
Period
From
to
Reset the filters
Tokens in total
time 
Input
of which from cache 
Output
per task 
Time in total
tokens 
Average per task
Average per session
Tasks
sessions %d
Spend by day
Time by day
%d d.
Day
Spend by hour
Time by hour
agent working hours
Hour
By project
tasks %d · sessions %d · 
Show only the project “%@”
Most expensive tasks
Longest tasks
top %d
 · tokens 
 · time 
Tasks
 and 
 · sessions %d · 
Input 
 · output 
Dark
Light
Beige
Unreviewed
tasks: %d
tickets: %d
working: %d
no runs
awaiting answer: %d
unreviewed: %d
Selected
Working · 
No runs
Tickets %d · Tasks %d
Tickets: %d · Internal tasks: %d
Tickets: %d, internal tasks: %d
Prompt editor…
Move left
Move right
Delete agent…
Agent management
Remove the star
Add a star
Working right now
%@, result not reviewed
All groups
No group
The connection 
For 
 no key file is set.
Could not open the key file 
Check the permissions on the key file 
Invalid key format 
Invalid queue address.
The server returned no HTTP reply.
 asks to repeat the refresh later.
%@ · HTTP %d. Repeat the refresh.
The server is busy. Repeat the refresh later.
 returned an unexpected data format.
The server returned an incomplete list of pages.
The queue changed while it was being read. Refresh it once more.
Invalid ticket number.
%@ changed during loading. Repeat the refresh.
Could not finish reading the conversation 
The ticket no longer needs a support reply.
Reading the server groups…
Checking the tickets that need a reply…
The agent is no longer available.
The “Need a reply” queue holds no ticket with the number “%@”.
Nothing matches the number “%@” in the group “%@”. Such tickets exist in the groups: 
Loading %d of %d · %@
Refreshed at %@ · %d of %d
. Loading interrupted: 
Could not refresh. 
Ticket number
Reset the number search
Search by ticket number in the chosen group
Server
Internal tasks
Need a reply
Group
On the server · %d
On the server · —
Loaded by the agent · %d
Refresh the tickets
Handed over for triage: %d
Triage · %d
Loading stopped.
Stop the loading
Board width
%d percent
New
Awaiting the client
Awaiting an external decision
Resolved
Ready for implementation
In implementation
Closed
Not stated
User
System
Author not stated
The server returned an unexpected ticket format.
Owner
Unassigned
Created
No data
Messages
Status
Author
Ticket details
Conversation in WMS
The ticket has no messages yet.
Internal note
export · HTTP %d
The JSON output exceeds 1 MB.
The export states no connected WMS server.
 changed. Refresh the ticket from the server or get a fresh export.
The export is unavailable. Check how long the link stays valid.
Could not read the JSON.
Invalid ticket address.
Line %d: %@
The reset time is unavailable
The reset has happened
%d d %d h until the reset
%d h %d min until the reset
%d min until the reset
< 1 min until the reset
Loading…
This file could not be opened as a photo.
My profile
Interface language
Untranslated strings stay in Russian.
Appearance
Chat photo
Choose a photo…
Replace the photo…
Reset
Dictation dictionary
The correct spelling replaces the recognised variants. List the variants separated by commas. A new rule applies the next time the microphone is switched on.
Nothing here yet.
Edit
Delete
Delete 
Add an entry
Correct spelling
Recognition variants separated by commas
Ready messages
Buttons under the message field in the card. A tap inserts the text where the cursor stands. The label may stay empty — the button then shows the beginning of the phrase.
Add a message
Message text
Button label, if a shorter one is needed
Allow AI - Command Center to use the microphone in System Settings.
Dictation finished with a delay. The recognised text is saved.
Dictate
Connecting…
Finish
Recognising…
You can pause. Press “Finish” when the text is ready.
Support
Developer
Marketing specialist
The app closed during a run. Check the task state before repeating.
The catalogue has no project agent “
The workspace file version is not supported.
Could not open %@. %@
The storage is unavailable. %@
Could not save the changes. %@
Could not save the draft. 
The coordinator found a finished run without a saved result. The request is restored as a draft.
The card source data changed. Compare the earlier result with the new brief.
State the area and the assignee.
The project for the import was not found. Choose a project on the board.
The agent “%@ · %@” is already in the catalogue. Change the assignee or the area before the import.
Could not save the changes.
Agent not found.
An agent with this name and area is already in the catalogue.
Wait until the agent’s active tasks finish first.
Choose another agent to hand the tasks over to.
The task was taken by 
Workspace not found.
No check is described for the shared resources.
No transfer destination is stated.
A destination may be stated only for a transfer.
The assignee stated no files to write.
Invalid path “%@”.
The path “%@” matches the name of an editor temporary file.
The path “%@” requires the working folder queue.
The path “%@” is not a regular file with a single link.
“%@” needs an existing parent directory.
the file sandbox check finished with code %d
Run
Hand-over
Source updated
Removed from the queue
Ticket material
Stage plan
Edits applied
Edit copies
Sent to the CLI
Handed to the agent
Received from the agent
Assignee limit
Continued after the limit
Stopped
Interrupted
Stage finished
Plan refinement
Run error
Check error
Checks blocked
Hand-over error
Action allowed
Action declined
Summary
Work
Review
full access
To triage
Queued
Awaiting answer
Tokens
Time
7 days
30 days
90 days
All time
Range
Automatically archive completed tasks
Agent to restore to
Task archive
The archive is unavailable.
Archive task
Tasks in Done without drafts or unread results will be archived.
The archive is empty
Archived on %@
Some task IDs are duplicated in the workspace.
Restore to board
Attachments
Choose an archived task
Days since last change
Add an agent to the project to restore the task to the board.
The archived task was not found.
No tasks found
Project settings…
Could not archive the task. %@
Could not read the task conversation.
The conversation is empty.
Search tasks and conversations
Previous page
Next page
Page %d
Draft
Choose a project agent to restore the task.
Agent connections…
Agent connections
Browser
Project browser
Open project browser…
Sign in to the site in this window. Agents use this project's browser session.
Host name from ~/.ssh/config
Uses this Mac’s SSH keys and verified host keys.
FTP username
FTP password (Keychain)
Require TLS
Enter a browser address beginning with http:// or https://.
Enter an SSH host name from ~/.ssh/config.
Enter an FTP or FTPS server and a username.
Could not save the project connections.
The FTP password contains invalid control characters.
Could not save the FTP password to Keychain (%d).
Could not read the FTP password from Keychain (%d).
Save the FTP password in the project connection settings.
Could not start the local connection for project tools.
Browser action
SSH command
FTP file upload
%d bytes
The agent reached its limit after acting in an external system. Verify the result before restarting.
Fast
Ultrafast
Speed
Standard
Response speed for %@: acceleration uses the limit up faster
Speed %@
Speed not applied
Invalid value in agent.modelDefaults.%@.speed: “%@”.
Speed %@ “%@” is unavailable for the chosen model: reset to “Standard”.
Analyzing the request
Reading files
Searching the project
Searching the web
Using a tool
Preparing a plan
Processing request
Last event %@ ago
Round %d of %d
Session / entire task
Total
Unattributed
Cached reads %@ · output %@
Run token usage
New tasks with write access run without a file sandbox and use the shared write queue.
No relay configured.
Maximum Anthropic calls
Leave blank for the usual limits. A custom cap includes auxiliary calls and may interrupt the review.
Check the Anthropic call limit.
"""#)
