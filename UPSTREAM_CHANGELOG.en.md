<!-- Auto-generated from deepseek-ai/deepseek-harness GitHub Releases by packaging/sync-upstream-changelog.mjs (en). -->

## v0.4.1-alpha.2 (2027-01-01)

### New Features

- Web search now supports image search by text or by an existing image, and displays thumbnails in search results.
- Added session deletion with cleanup of related subagents, side conversations, and scheduled tasks.
- Added in-place editing and saving for sidebar files (UTF-8 only).

### Improvements

- The composer now supports expanding and collapsing long drafts with height transitions and mobile keyboard support.

### Bug Fixes

- Fixed MCP servers failing to connect when their instructions exceed the size limit.
- Fixed Windows Chinese IMEs deleting text after a selection when replacing the selected text.
- Fixed the confirmation dialog layout when archiving a session with active background jobs.
- Fixed Computer Use on Windows failing to activate minimized windows or windows on another virtual desktop.

### Chores

- Synced several Cordis upstream changes: added fiber.setInject(), plus fiber.settle() / fiber.snapshot / Fiber.then, Fiber.await() now rejects with the original thrown value and clears failures on dispose, ctx.get() drops its strict parameter and matches property access, and several types changed. See the upstream Cordis PRs [cordiverse/cordis#277](https://github.com/cordiverse/cordis/pull/277), [cordiverse/cordis#307](https://github.com/cordiverse/cordis/pull/307), [cordiverse/cordis#332](https://github.com/cordiverse/cordis/pull/332), [cordiverse/cordis#398](https://github.com/cordiverse/cordis/pull/398), [cordiverse/cordis#400](https://github.com/cordiverse/cordis/pull/400), [cordiverse/cordis#401](https://github.com/cordiverse/cordis/pull/401), [cordiverse/cordis#410](https://github.com/cordiverse/cordis/pull/410), [cordiverse/cordis#415](https://github.com/cordiverse/cordis/pull/415), [cordiverse/cordis#428](https://github.com/cordiverse/cordis/pull/428), [cordiverse/cordis#443](https://github.com/cordiverse/cordis/pull/443), [cordiverse/cordis#451](https://github.com/cordiverse/cordis/pull/451), [cordiverse/cordis#452](https://github.com/cordiverse/cordis/pull/452), [cordiverse/cordis#463](https://github.com/cordiverse/cordis/pull/463), [cordiverse/cordis#466](https://github.com/cordiverse/cordis/pull/466), [cordiverse/cordis#467](https://github.com/cordiverse/cordis/pull/467), [cordiverse/cordis#475](https://github.com/cordiverse/cordis/pull/475), [cordiverse/cordis#503](https://github.com/cordiverse/cordis/pull/503), and [cordiverse/cordis#527](https://github.com/cordiverse/cordis/pull/527) for technical details, and follow the upgrade guide to adapt.
- Added the session/before-append plugin validation event, letting plugins reject appends before the session log is written.

## v0.4.1-alpha.1 (2026-12-29)

### New Features

- Upgraded Auto Review mode for more accurate decisions and fewer interruptions to users.
- Five session modes are simplified to Agent Mode; Chat Mode and Traditional Mode can be toggled independently in Advanced settings.

### Improvements

- Tuned Markdown typography to improve short-reply readability with tighter heading, link, and paragraph spacing and clearer nested list indentation.
- Improved failed-turn messages to show localized causes by error code, with raw errors moved into expandable details.
- Subagents can now select models by provider, allow the parent model separately, and lock the default selection.
- Computer Use can now be enabled or disabled per agent preset; Minimal mode does not include it by default.
- Sidebar preview now opens plain text in the code viewer with in-file find, copy, and line navigation; see the upgrade guide to migrate.

### Bug Fixes

- Fixed an issue where sending a new message while idle with a preserved queue showed it as a chat bubble that could not be edited or deleted.
- Fixed an issue where older Sessions could fail to migrate and continue; migration now preserves the original permission preset, sandbox mode, and approval policy.
- Fixed the session preset label disappearing on narrow title rows; the preset icon now stays visible with its name and description shown on tap or hover.
- Fixed the “Quote text” floating pill being included when selecting chat text.
- Fixed Computer Use on Windows false WINDOW_CHANGED reports for some static windows, which prevented clicking by screenshot coordinates.
- Fixed background web page input stealing focus from the main window in Desktop, so background input no longer interrupts editing in the main window.
- Windows now asks for confirmation before a workspace or folder is added inside the app installation directory.
- Fixed tool subprocesses failing to start under the workspace-write sandbox in Linux AppImages by mounting the AppImage runtime directory read-only.
- Fixed the Linux Python SDK runtime being unable to enable the Landlock sandbox.

### Chores

- Cordis package name resolution now supports redirecting cordis and @deepseek-ai/cordis to the same module instance.
- Synced several Cordis upstream changes: `ctx.use()` replaces `ctx.plugin()`, the lifecycle moves to the `id` / `isLive` / `isReady` / `isDisposed` APIs, `FiberError` replaces `CordisError`, `ctx.serial()` / `ctx.bail()` change termination rules, and `fiber.signal` changes abort timing; follow the upgrade guide to migrate.
- Adjusted the deepseekAccount module by splitting out the notification and chat history export interfaces; follow the upgrade guide to migrate.
- Use `ctx.agentPresets.select(agent, id)` instead of `ctx.agentPresets.recompose()`; follow the upgrade guide to migrate.
- Bash and PowerShell now share the `@deepseek-ai/dsh-shell-local` one-shot command lifecycle, and cancellation and timeout handling is fixed; follow the upgrade guide to migrate.
- The `writeText` and `writeBytes` APIs now require an explicit creation mode via `FsWriteOptions`, and SSH moves to protocol 4; follow the upgrade guide to migrate.
- Upgraded the pi-ai adapter and OAR runtime to 1.12.0; see the upgrade guide for configuration migration.
- Added a `tool.call.annotation` accessory slot to the tool-call UI extension APIs.
- Added the Session search plugin to the Experimental section in Plugins.

## v0.4.0-rc.2 (2026-12-29)

### Bug Fixes

- New files created via write, apply_patch, and similar tools now use 0644 instead of the previous restrictive 0600 permissions.
- Fixed the fork button not showing on some completed or manually stopped turns.

## v0.4.0-rc.1 (2026-12-26)

### New Features

- Add session full-text search: the sidebar now searches session titles, message text, thinking, and tool calls, and the model search tools use the same index.
- Added auxiliary model configuration, letting titles, translation, Timeline, and Auto review choose a model per task. See the upgrade guide for migration.
- Workspaces can now be configured with multiple local folders.

### Improvements

- Improve responsiveness in long conversations while loading, scrolling, typing, streaming, and switching.
- Improved queued messages after Stop, which can now be resumed from the composer's primary button.
- Improved the Session panel background job list: foreground commands are hidden until promoted, and task descriptions are shown first.
- Improve chat text quoting: refine quote detection and preserve Markdown formatting in quoted content.
- New sessions inherit the agent team toggle state.
- Improved CUA mouse and keyboard input with relative mouse movement and better system input authorization and target app activation.
- CUA now shows a paused state while waiting for approvals, questions, or plan reviews, along with a new status hint pill.
- The plugin manager now uses two-column navigation with a sticky search bar, places Connectors and custom MCP servers in the sidebar, and improves the Computer Use details view.
- Improved MCP server import with Kimi Code, ZCode, and Antigravity sources and refined handling of the import list.
- Improve the layout, spacing, icons, and error handling of plugin and connector recommendation cards.
- Improved composer statistics: generation speed now appears after the first Session step finishes, and turn and step counts come from Session stats.
- Improved hover interaction responsiveness for large diffs in the Forge changes view.
- Improved sidebar PDF and Office previews with smoother scrolling and zooming for long documents.

### Bug Fixes

- Fix forked subagents missing context from the current turn.
- Fix unnecessary image quality loss from downscaling under the DeepSeek low pixel budget.
- Fixed requests with tall screenshots being rejected by the model service on custom models.
- Fixed system prompt identity, runtime context, and tool order edits restarting services instead of applying live.
- Fix Windows CUA clicks and drags being offset when monitors use different display scaling.
- Fixed macOS window captures selecting the CUA overlay and failing.
- Fixed macOS CUA reporting unknown key names for common key aliases.
- Fix the Test connection button staying disabled after saving a secret on a custom MCP server page until you switch pages.
- Fixed image display, file uploads, slash command recognition, keyboard button interaction, and post-restart streaming continuity and interruption source detection in QQ and Lark IM channels.
- Fixed intermittent Session listing failures on Windows when multiple processes create Sessions at the same time.
- Fixed the code review page failing to load GitHub data on Windows, and it now prompts to install gh or glab when needed.
- LiveShare now supports sharing PTC sessions and uploading images and files from the composer.
- Fixed workspace change snapshots unexpectedly triggering repository Git filters, hooks, and file monitors.
- Fix the view agents tool summary counting the root agent as a subagent.
- Fixed the model selection menu and context usage panel drifting away from their trigger buttons while model output streams.
- Fixed greetings occasionally appearing on the blank home after sign-in.
- Fixed floating windows continuing to follow the pointer after releasing the mouse in right sidebar embedded pages.
- Fixed right sidebar layout transitions causing text reflow and reading position shifts when switching Sessions.
- Fixed Desktop update restarts timing out while plugins keep long-lived connections open, and the confirmation dialog now lists the Sessions and background jobs that will be interrupted.
- Fixed Desktop potentially losing its update channel subscription.
- Fix the Windows Python SDK runtime failing to find bundled native modules when launched from a non-system drive.
- Fixed the plus menu closing immediately when opened while typing a path.

### Chores

- Adjust context compaction and output limits: compact later and generate summaries directly while keeping tool results intact; replace all answered history with a checkpoint that references recent conversation. Check custom configs against the upgrade guide.
- Sync upstream Cordis fiber task support: `Fiber` now exposes `signal` and `task()` to abort and await async work during unload.
- Adjusted the Cordis associated service key separator from . to :, with legacy keys still supported. See the upgrade guide for migration.
- Adjusted Cordis event listener options so ctx.on() and ctx.once() accept only an EventOptions object. See the upgrade guide for migration.
- Upgraded the pi-ai dependency to 1.11.0.
- Adjusted model setting defaults: new DeepSeek models now enable text and image input by default, and the Off reasoning level supports editing the API value.
- Computer Use instructions now load on demand through the `cua` skill, reducing system prompt length and context overhead.
- Standardize the PTC runtime on `scoped-repl`, deprecate other execution-mode options, and follow the upgrade guide to migrate custom configs.
- Adjusted the PTC tools:sdk prompt structure to list each tool's description, inputs, and tools.<name> signature in its own section.
- Use `agents.create` instead of `AgentLoop.create` to create agents; see the upgrade guide for migration.
- Refactored Agent startup to use AgentFactory.start. Developers should follow the upgrade guide for migration.
- Refactored the Agent and SubAgent interfaces, removing the agentCarrier and parentAgentOptionsForDelegation exports. Plugins should follow the upgrade guide.
- The agent/request-finish event now replaces agent/request-error in the Agent Loop. See the upgrade guide for migration.
- Refactored the Session fork APIs to unify branch Session creation and fixed forks of crashed Sessions including the crashed turn. Developers should follow the migration guide.
- SessionPersistence now exposes capabilities and reserveDeletion interfaces.
- Add an API to delete all sessions in a specified Workspace, and update the `workspace/session-stop` parameters; see the upgrade guide for migration.
- Removed the workflow and Ralph tools, and custom profiles and plugins should follow the upgrade guide.
- Removed the subagent structured-output protocol; callers now read the final reply, and migration steps are in the upgrade guide.
- Custom presets and plugins now declare the native or PTC tool registry directly. The @deepseek-ai/dsh-agent-tool-presentation selector was removed; see the upgrade guide for migration.
- Added rendering slots for sidebar workspace actions and marks.
- Update custom MessageSourceMap augmentation to target `@deepseek-ai/dsh-llm/types`; see the upgrade guide for migration.
- Adjusted the system prompt so the coding assistant gives brief progress updates during multi-step tool tasks in Standard, PTC, and Creator modes.
- Plugins generated in Creator mode are now enabled automatically, with no manual enable step in the plugin manager.
- Tool calls inside run_code now inherit the sandbox escalation approved for the program.
- TypeScript 7.1 is now the default compiler, with TypeScript 6 available as the legacy fallback.
- Added Thread-as-Chat support to IM channels and unified chat resolution and message delivery.
- Web now follows the same product analytics mechanism as Desktop.
- Linux desktop now supports installing, repairing, and removing the dsh terminal command from the app menu, with improved app entry points and window behavior.
- Windows desktop now supports native ARM64 packaging, signing, and updates.
- Invalid desktop credential files now show the reason and can be reset. See the upgrade guide for migration.
- Sidebar file previews now use CodeMirror, with smoother scrolling for long files and in-file search.
- Split the Forge service and worktree logic: Forge is divided into the `status`, `actions`, `code`, `review`, `discussion`, and `viewer` sub-services, and worktree logic is separated from Forge code review. Migrate related interfaces per the upgrade guide.

## v0.4.0-alpha.3 (2026-12-26)

### Improvements

- Improve responsiveness in long conversations when typing, loading, or switching the sidebar.

### Bug Fixes

- Fix compaction summary requests not using the current session's reasoning effort, which broke prompt caching.

### Chores

- Update custom MessageSourceMap augmentation to target `@deepseek-ai/dsh-llm/types`; see the upgrade guide for migration.

## v0.4.0-alpha.2 (2026-12-26)

### New Features

- Add session full-text search: the sidebar now searches session titles, message text, thinking, and tool calls, and the model search tools use the same index.

### Improvements

- Improve responsiveness in long conversations while scrolling, typing, streaming, and switching.
- Improve the layout, spacing, icons, and error handling of plugin and connector recommendation cards.
- Improve chat text quoting: refine quote detection and preserve Markdown formatting in quoted content.
- New sessions inherit the agent team toggle state.

### Bug Fixes

- Fix forked subagents missing context from the current turn.
- Fix unnecessary image quality loss from downscaling under the DeepSeek low pixel budget.
- Fix Windows CUA clicks and drags being offset when monitors use different display scaling.
- Fix the Test connection button staying disabled after saving a secret on a custom MCP server page until you switch pages.
- Fix the Windows Python SDK runtime failing to find bundled native modules when launched from a non-system drive.
- Fix the view agents tool summary counting the root agent as a subagent.

### Chores

- Adjust context compaction: compaction now happens later and generates summaries directly while keeping tool results intact; check custom configs against the upgrade guide.
- Sync upstream Cordis fiber task support: `Fiber` now exposes `signal` and `task()` to abort and await async work during unload.
- Computer Use instructions now load on demand through the `cua` skill, reducing system prompt length and context overhead.
- Standardize the PTC runtime on `scoped-repl`, deprecate other execution-mode options, and follow the upgrade guide to migrate custom configs.
- Use `agents.create` instead of `AgentLoop.create` to create agents; see the upgrade guide for migration.
- Split the Forge service into six sub-services (`status`, `actions`, `code`, `review`, `discussion`, `viewer`); see the upgrade guide for migration.
- Add an API to delete all sessions in a specified Workspace, and update the `workspace/session-stop` parameters; see the upgrade guide for migration.
- TypeScript 7.1 is now the default compiler, with TypeScript 6 available as the legacy fallback.

## v0.4.0-alpha.1 (2026-12-23)

### New Features

- Added auxiliary model configuration, letting titles, translation, Timeline, and Auto review choose a model per task. See the upgrade guide for migration.
- Workspaces can now be configured with multiple local folders.

### Improvements

- Improved CUA mouse and keyboard input with relative mouse movement and better system input authorization and target app activation.
- CUA now shows a paused state while waiting for approvals, questions, or plan reviews, along with a new status hint pill.
- Improved MCP server import with Kimi Code, ZCode, and Antigravity sources and refined handling of the import list.
- Improved composer statistics: generation speed now appears after the first Session step finishes, and turn and step counts come from Session stats.
- Improved hover interaction responsiveness for large diffs in the Forge changes view.
- Improved sidebar PDF and Office previews with smoother scrolling and zooming for long documents.
- The plugin manager now uses two-column navigation with a sticky search bar, places Connectors and custom MCP servers in the sidebar, and improves the Computer Use details view.
- Improved queued messages after Stop, which can now be resumed from the composer's primary button.
- Improved the Session panel background job list: foreground commands are hidden until promoted, and task descriptions are shown first.

### Bug Fixes

- Fixed requests with tall screenshots being rejected by the model service on custom models.
- Fixed the model selection menu and context usage panel drifting away from their trigger buttons while model output streams.
- Fixed greetings occasionally appearing on the blank home after sign-in.
- Fixed image display, file uploads, slash command recognition, keyboard button interaction, and post-restart streaming continuity and interruption source detection in QQ and Lark IM channels.
- Fixed macOS window captures selecting the CUA overlay and failing.
- Fixed floating windows continuing to follow the pointer after releasing the mouse in right sidebar embedded pages.
- Fixed right sidebar layout transitions causing text reflow and reading position shifts when switching Sessions.
- Fixed intermittent Session listing failures on Windows when multiple processes create Sessions at the same time.
- Fixed Desktop update restarts timing out while plugins keep long-lived connections open, and the confirmation dialog now lists the Sessions and background jobs that will be interrupted.
- Fixed the code review page failing to load GitHub data on Windows, and it now prompts to install gh or glab when needed.
- LiveShare now supports sharing PTC sessions and uploading images and files from the composer.
- Fixed workspace change snapshots unexpectedly triggering repository Git filters, hooks, and file monitors.
- Fixed Desktop potentially losing its update channel subscription.
- Fixed the plus menu closing immediately when opened while typing a path.
- Fixed system prompt identity, runtime context, and tool order edits restarting services instead of applying live.
- Fixed macOS CUA reporting unknown key names for common key aliases.

### Chores

- Adjusted the Cordis associated service key separator from . to :, with legacy keys still supported. See the upgrade guide for migration.
- Adjusted Cordis event listener options so ctx.on() and ctx.once() accept only an EventOptions object. See the upgrade guide for migration.
- Upgraded the pi-ai dependency to 1.11.0.
- Adjusted context compaction and output limits: answered history is replaced and recent conversation referenced, oversized summary requests shrink and retry, and output limits are lowered with retries when needed.
- Adjusted model setting defaults: new DeepSeek models now enable text and image input by default, and the Off reasoning level supports editing the API value.
- Refactored the Session fork APIs to unify branch Session creation and fixed forks of crashed Sessions including the crashed turn. Developers should follow the migration guide.
- Refactored Agent startup to use AgentFactory.start. Developers should follow the upgrade guide for migration.
- Refactored the Agent and SubAgent interfaces, removing the agentCarrier and parentAgentOptionsForDelegation exports. Plugins should follow the upgrade guide.
- The agent/request-finish event now replaces agent/request-error in the Agent Loop. See the upgrade guide for migration.
- Adjusted the system prompt so the coding assistant gives brief progress updates during multi-step tool tasks in Standard, PTC, and Creator modes.
- Plugins generated in Creator mode are now enabled automatically, with no manual enable step in the plugin manager.
- Removed the workflow and Ralph tools, and custom profiles and plugins should follow the upgrade guide.
- Removed the subagent structured-output protocol; callers now read the final reply, and migration steps are in the upgrade guide.
- Tool calls inside run_code now inherit the sandbox escalation approved for the program.
- Adjusted the PTC tools:sdk prompt structure to list each tool's description, inputs, and tools.<name> signature in its own section.
- Custom presets and plugins now declare the native or PTC tool registry directly. The @deepseek-ai/dsh-agent-tool-presentation selector was removed; see the upgrade guide for migration.
- SessionPersistence now exposes capabilities and reserveDeletion interfaces.
- Split the worktree logic out of Forge code review. Migrate related APIs per the upgrade guide.
- Added rendering slots for sidebar workspace actions and marks.
- Added Thread-as-Chat support to IM channels and unified chat resolution and message delivery.
- Web now follows the same product analytics mechanism as Desktop.
- Linux desktop now supports installing, repairing, and removing the dsh terminal command from the app menu, with improved app entry points and window behavior.
- Windows desktop now supports native ARM64 packaging, signing, and updates.
- Invalid desktop credential files now show the reason and can be reset. See the upgrade guide for migration.
- Sidebar file previews now use CodeMirror, with smoother scrolling for long files and in-file search.

## v0.3.0-rc.5 (2026-12-23)

### Improvements

- Improve pwsh tool parameter compatibility so commands run directly when `description` is omitted, and improve status display for foreground commands that time out and move to the background

## v0.3.0-rc.4 (2026-12-17)

### Improvements

- Improve Bash tool parameter compatibility so commands run directly when `description` is omitted at execution time.

## v0.3.0-rc.3 (2026-12-16)

### New Features

- Enabled the Computer Use (CUA) plugin by default and improved guidance and reminders for agents and users

### Improvements

- Improved the Computer Use (CUA) screen-cast preview with a virtual pointer that shows the agent's movement path and click locations

### Bug Fixes

- Fixed Chat mode bringing in unexpected extra tools when plugins are enabled
- Fixed macOS CUA window captures selecting the virtual pointer or glow hint panel
- Fixed Windows CUA fully releasing pressed keys and mouse buttons after an operation fails or is cancelled
- Fixed Windows CUA treating transient UWP windows as operable and falsely reporting scaled-capture size failures

## v0.3.0-rc.2 (2026-12-14)

### New Features

- Enable Computer Use from Built-in plugin configuration in the Plugins page.

### Bug Fixes

- Sign the Computer Use helper distributed via npm.
- Fix startup failures caused by deprecated `agents` configuration in legacy profiles.
- Fix unexpected section expansion behavior in the session panel.

### Chores

- Add an official cua-mcp profile template that launches directly with `dsh --profile cua-mcp`.

## v0.3.0-rc.1 (2026-12-12)

### New Features

- Add a code review page for your related pull requests: view and act on them in one place, open a conversation with the agent inside the page, and open a single change request as a right-sidebar tab.
- Add the ability to install and manage MCP and CLI connectors, with official connectors for Linear, Notion, Tencent Docs, Feishu, WeCom, Tencent Meeting, and DingTalk. Manage accounts and authorization in one place, load MCP tools on demand, and import MCP servers from Codex and Claude Code.
- Add Web remote connection settings with QR codes, sign-in links, and device pairing management, plus a standard connection authentication API for plugins.
- Add the Session panel: view environment, change requests, subagents, side conversations, background jobs, and other details in summary or detail views.
- Add read/unread status for sessions, mark finished sessions unread, and switch the status from the session menu or a keyboard shortcut; improve returning to recent sessions while preserving sidebar state.
- Import DeepSeek conversations from your signed-in DeepSeek account and use the built-in Chat mode; see the [Import DeepSeek chats guide](https://deepseek-harness.github.io/deepseek-harness/en/guide/deepseek-chat-import).
- Voice input now supports DeepSeek cloud transcription.
- The plugin market can add Git repositories, including private ones, as plugin sources.
- The experimental Read aloud plugin uses DeepSeek text-to-speech to read completed assistant replies aloud.
- Add an experimental session auto-resume plugin. After a restart, it can resume interrupted sessions either automatically or after explicit confirmation.
- Add an experimental Timeline plugin to view the agent task tree, blockers, progress reports, and Session discussions.
- Add experimental side conversations: use `/side` to branch the current conversation into the right sidebar, then rename, archive, or reopen it.
- Add an experimental IM plugin for QQ, Telegram, Feishu, and Lark. Create or bind bots by QR code, and start tasks and exchange text, rich text, and media in group and private chats.

### Improvements

- The workspace menu now includes Archive all sessions, which archives every unarchived session in the workspace at once.
- Insert references to sidebar Sessions or selected files into the conversation draft.
- The right-sidebar file tree can open directory links from messages and expand directories outside the worktree.
- Press ↑ in an empty composer to recall sent text from this conversation, then use ↑ or ↓ to browse it without overwriting a draft you are editing.
- Copy the current session ID from the session header’s More menu.
- Chat and Trajectory show system instruction updates by source. Trajectory also shows the prompt in effect and which tools were added or removed.
- Opt in to reminders that prompt the agent to review unfinished tasks after a configurable number of assistant messages without a list update.
- Use `@` in chat to find and reference installed plugins, so the agent can see their versions, install locations, and whether they’re enabled.
- Improve fuzzy and cross-language matching in search lists (for example, cpt finds /compact), and add name and path search to the workspace picker for new sessions.
- web_fetch shows readable causes and suggested actions for network failures.
- The /office command now covers Word, PowerPoint, and Excel. Migrate old format-specific commands and custom settings. Office guidance also explains how to work with existing PDFs using pypdf, included with Python.
- Preview manual or automatic compaction summaries in the right sidebar from the compaction entry in the conversation.
- Drag another regular session from the list into the right sidebar to continue chatting without leaving the current session.
- Improve worktrees and local changes: worktrees can stage and commit changes in workspace-write mode, be created from remote branches with custom names, or be created after the first message; local changes support staging, restoring, and viewing other branches and worktrees. Also improve change request status feedback, narrow-window layouts, and diff review, and fix worktree base comparisons and PRs touched inside PTC programs not being bound.
- Improve the subagent conversation experience to match main conversations: attach images, switch the current session model, and update available models, with clearer parent/child message attribution and notifications plus smoother authorization settings.
- Improve subagent–parent interaction and state sync, refining sidebar selection, inherited-message dividers, stop reasons, and reminders shown while waiting.
- Improve PTC presentation: tool rows in work steps use a consistent layout, collapsed program calls summarize subcall activity and count, and `run_code` and `cua_run_code` calls in conversations collapse into expandable summaries by default.
- Delivery and model-retry rows now share the display and Inspect actions of tool rows. Retry records can open the corresponding request directly in Trajectory.
- Improve DeepSeek image uploads with concurrent transfers, rate-limit retries, and handling for unresponsive uploads; the pi-ai adapter now resizes images within size and byte limits and estimates image tokens correctly. Custom image configs need migration per the upgrade guide.
- Improve overall performance: speed up startup and loading for the home page, Plugin page, and Sessions; make streaming, long-conversation scrolling and turn navigation, right-sidebar resizing, workspace file search, subagent lists, and Session lists more responsive; and reduce memory use and Markdown table/list jank.
- General settings are grouped by purpose. In model settings, drag to reorder models or use dedicated controls to replace or clear API keys.
- Improve the Plugin page and plugin management: refine install, update, failure, and restart flows; plugin refresh shows progress and counts; plugin settings and enable/disable entry points are available from the Plugin page; remove the Plugin Manager entry from Settings.
- Improve the sidebar terminal: hand a taken-over Agent terminal back to the Agent to restore its input control.
- Improve automation task recommendations, deletion dialogs, and session indicators, and add a Weekly review recommendation.
- Open Settings from the desktop application menu and see its current shortcut when it uses a single key combination.
- Improve interface display and list interactions with consistent icons, alignment, and spacing, improved sidebar scrolling and drag-and-drop ordering, and fixes for display issues.

### Bug Fixes

- Fix pending messages being lost after unexpected errors before a step starts.
- Fix typed answers being lost when a question card closes early and edits being lost when a queued message is taken; the lost content is now kept in the composer draft.
- Fix draft attachments being lost when switching sessions; uploads and image previews are retained.
- Fix sessions getting stuck after switching models when the first request overflows the context; recovery and /compact summarize with the model that last answered.
- Fix live configuration reloads restarting plugins and invalidating SDK handshakes or open Sessions when persona or sandbox settings change.
- Fix the composer staying locked as Session unavailable after the Host lists a Session again, which required a page reload.
- Fix custom Anthropic routes being rejected when tool-list changes invalidate the thinking signature.
- Fix multi-column tables in replies overflowing the message width: they now wrap within the text and scroll horizontally inside the table only when still too wide.
- Fix the Web client getting stuck reconnecting after a dropout on a slow network.
- Fix HTTP streaming requests failing on GET/HEAD when a request body was still attached.
- Fix an intermittent SDK startup check timeout on some Linux systems caused by the CLI hanging after printing its version.
- Fix the default model and reasoning effort for new sessions being reset when signing back in with only a DeepSeek account.
- DeepSeek Messages and pi-ai adapters retry requests with invalid tool arguments and keep the turn going.
- Fix excessive memory retention after read and glob process large files or result sets.
- Fix replies misrendering dollar amounts as math formulas and unclosed `$$` delimiters causing later body text to display incorrectly.
- Fix the first click on an inactive macOS Desktop workspace window only activating the window instead of also performing the action.
- On macOS, Home and End in the composer move to the start or end of the line instead of scrolling.
- Fix spaces and punctuation submitted by some Chinese input methods not reaching the sidebar terminal on mobile devices.
- Fix the trajectory page and timeline placing the continued turn before imported turns after resuming an imported conversation.
- Fix line breaks typed beside quoted messages in the composer being lost after sending, which merged follow-up text and multiple quote groups into one block.
- Fix message quoting: the final paragraph of a message can now be quoted, and the quote button stays aligned when the selection crosses inline code.
- Fix file references so nonexistent @ paths are not shown as references and references no longer point to the wrong file when switching sessions.
- Fix the context menu actions Copy link address, Copy file path, and Copy folder path failing when DSH is accessed over a LAN HTTP address.
- Fix copy buttons doing nothing when the browser refuses clipboard writes.
- Fix Desktop Office previews switching to a simplified view after zooming in or widening the side panel.
- Keep completed work visible in the step summary while the agent thinks about what to do next.
- Fix schedule clocks appearing on sessions that only created or edited a task.
- Fix sidebar row actions appearing and truncating the title when a menu is opened from the session header.
- Fix forks created in this browser appearing at the bottom of manually ordered lists. New forks are placed above their source session.
- Fix spacing around chat bubbles and between rows of preview images, as well as empty space and misaligned scrollbars beside wide tables.
- Fix scroll-position jumps when loading earlier turns in the experimental Statistics view. Display preferences are remembered in the browser.
- Fix floating UI drifting during streaming.
- Fix settings forms being unable to save entries whose config is overridden by a home patch. Saving now updates that override, and resetting returns to the value inherited by the current profile.
- Fix input freezes and an unresponsive close button when dragging the Windows installer at completion, and fix leftover system registrations and unreported cleanup failures after uninstalling.
- Fix a case where pi-ai routes could misclassify upstream errors relayed by a gateway as non-retryable.
- Fix plugin popovers being clipped by the edge of the fully open sidebar drawer on narrow screens.
- Tool calls that request fewer sandbox permissions now use their current permissions instead of being rejected. Requests for broader access still require approval.
- Fix Open in app failing to launch VS Code, Cursor, and other Electron editors on Windows desktop.
- Fix Cmd+W not closing the desktop window while the usage or top-up page is open.
- Fix error diagnostics so nested errors include their stack traces and errors without a stack trace are explicitly marked.
- Fix generic Web app install icons appearing square by adding transparent rounded corners.
- Fix run_code timeouts and interruptions not promptly cancelling in-flight tool calls.
- Fix characters getting out of order or the cursor moving to the wrong position when typing an @ path.
- Fix restoring older sessions in single-file runtimes such as the Python wheel.
- Fix the error when adding an uncataloged model to a built-in provider that offers multiple protocols; it now explains the reason and points to the custom model API.
- Fix the model picker closing unexpectedly when you click a group heading or blank space.
- Fix experimental personalized pages failing to be created in the background.
- Fix missing entries in desktop diagnostic operation history when distinct log files are mistaken for duplicates or Windows temporarily cannot open a file.
- Fix the reasoning level for disabling thinking on pi-ai models.
- Fix the history turn rail staying hidden when there is enough gutter space; it now shows or hides according to the available space.
- Fix the running status row being included when copying an assistant reply. Copying now includes only the reply text.
- Error messages now explain why operations such as sending a message or searching workspace files failed.
- Fix submitted answers from Web question cards retaining the Recommended suffix on the selected option.
- Tool failures now return structured error names and codes, and cancellation reasons display a clear explanation. Some existing error codes have been renamed; follow the upgrade guide.
- Use an opaque sidebar background instead of frosted glass in fullscreen on the macOS desktop app.
- Fix missing system-reminder markers on injected time readings.
- Update grep and glob so unreadable paths no longer discard matches: return partial results and mark the search incomplete.
- Fix duplicate Zod installations when installing DSH with npm, reducing disk usage.

### Chores

- Raise the Node.js minimum to 24.22.3 / 26.13.1, upgrade clients to React 19, and support both TypeScript 6 and TypeScript 7 for builds.
- Upgrade to Cordis 4.0.0-rc.12 and adapt Loader/Include APIs, YAML parsing, and config validation; unify service access errors; make ctx.emit() run all listeners and aggregate thrown errors; restrict HMR to evaluated modules.
- Plugins now load from the dependency paths declared by their bundles, preventing startup failures when another plugin brings in a package with the same name.
- Remove the `agent-loop` factory methods and declarative `agents` config; Agent creation and resumption now go through `ctx.agents`, and plugins should follow the upgrade guide.
- Adjust responsibilities across Session plugins: separate lifecycle, data state, and client-side projections. Session.create and related APIs are deprecated; custom configs and extensions must follow the upgrade guide.
- Adjust the model catalog and default-model initialization interfaces.
- Adjust branched-session creation APIs: custom fork calls must supply both the full history and parentSource.
- SDK session resume accepts a permissionMode that overrides stored permissions.
- Add an `sdk-preset` profile to the SDK with the same Agent presets as Web and live configuration reloads.
- Standardize how frontend plugin packages are loaded, with the framework installing styles on mount; provide ui-slots, ui-primitives, ui-dockkit, and ui-react as replaceable plugin packages.
- Web plugins can enable experimental JavaScript and style isolation per package. Update selectors that depend on the old slot DOM hierarchy and adjust code that uses the changed global hooks.
- Support Cordis plugin configuration on the frontend as well as the backend, with live synchronization for volatile fields.
- The Cordis creation-mode inspection tools are now merged into cordis_inspect, which can report the running DSH version. The tool is available in standard profiles and SDK defaults, SDK defaults can also connect to MCP servers, and sdk-minimal stays lean.
- Update the plugin development guidance to require progress bars for long operations that users wait for or monitor.
- Update system instructions incrementally by source and rebuild them after compaction. SDK user prompts accept a per-message time zone and fall back to the runtime time zone when available; custom integrations must follow the upgrade guide.
- Upgrade the pi-ai adapter to 1.9.0, updating the model catalog and request defaults.
- Deployments can add pi-ai model routes without replacing user configuration. Both appear in model settings.
- The API-key provider is now labeled DeepSeek API to distinguish it from the DeepSeek account provider. Model, search, and web-fetch requests use ctx.deepseekAuth for authorization; custom compositions and related plugins must follow the upgrade guide.
- DeepSeek requests include platform and version information; the model selector removes the Off option and supports custom reasoning levels.
- Tool extensibility now uses composable Native and PTC registries instead of tool executors. Custom plugins and configurations need to migrate to the new APIs.
- Adjust PTC runtime: Node PTC now uses a persistent scoped REPL by default, supports redeclaration and inspect-based result display, truncates oversized output, and lets you disable Node built-in modules through configuration; Python PTC is removed. Also fix persistent programs rebuilding their state after errors, Session restore or fork, and workspace changes.
- File editing mode now uses `apply_patch`.
- Add `writeBytes` to the filesystem API to write bytes unchanged locally, in a sandbox, or over SSH.
- Add optional read-only tools for listing workspaces and sessions. Web also offers an opt-in tool for agents to send text on request to other regular sessions in the same runtime, including across workspaces.
- Adjust list_agents to also return subagent concurrency usage, the limit, and member lists; callers reading structured results must look up members in the agents field.
- Office tools are now named `document_*`. PDF rendering supports backend selection and prefers Poppler when available; Linux builds use native LibreOffice binaries instead of WASM.
- Improve Computer Use (experimental): unify and refine keyboard and mouse input authorization, support background input and dragging, and suppress automated actions while the user is interacting. Improve window handling across desktops and for minimized or occluded windows, and refine app launching, cross-session authorization, and permission prompts.
- Computer Use previews the system window it most recently operated in the current turn as a floating window on desktop.
- Computer Use can be served to external harnesses as an MCP server through cua-mcp, and cua_run_code is available by default in Standard mode and in SDK, headless, and similar integrations.
- Adjust code review and worktree extension interfaces: plugins can register review lenses, line annotations, and toolbar, file-menu, and comment-box actions; frontend slots add sidebar row trailing content and custom home-page headings, while embedded conversations must handle workspace selection explicitly. Session cwd now controls file views and workspace-write scope, Git writes in worktrees require additional authorization, worktrees use enter_worktree / exit_worktree, and working_directory and delegated cwd parameters are removed.
- Workspace change recording now times out each Git command after 3 seconds by default, reducing delays to tool calls. Timed-out recording skips that turn’s change cards.
- Add experimental native Office document previews on Desktop: preview in the sidebar or a floating window, zoom in or out, select content, and present slides in full screen using native shared textures and frame forwarding. Reduce texture synchronization overhead and fix rendering deadlocks on corrupted documents on Windows.
- Add an optional CodeMirror file preview: once enabled, code previews gain in-file search, match navigation, and one-click copy.
- The personalized recommendations plugin is enabled by default, and recommendations appear directly in the agent’s replies.
- Restore enable/disable controls and access to details for the experimental persistent terminal plugin; it remains disabled by default after installation.
- Adjust the optional SQLite session store: enable it manually, import from JSONL, and use compressed frames plus row-based event storage with SQL queries, call statistics, idle-session archiving, and on-demand compaction. Commits yield the event loop and coalesce concurrent batches; JSONL remains the default.
- Improve LiveShare shared sessions: let viewers take part in more actions, speed up opening shares, and fix local Markdown images for viewers, desktop presenter sign-in, and reconnecting with the same link after disconnects.
- Update the experimental developer tools: add main-thread stall detection, slot declarations, and layout positioning.
- When launched from source, the main process saves a heap snapshot as it nears its heap limit and a diagnostic report on fatal errors.
- Session status moves to dsh-client-ui-session-status; plugins reading it must add it to inject.
- Plugins can submit observations to existing automation tasks, where the data is delivered alongside the saved task instruction.
- Add a user-actions extension slot so plugins can add actions to the user message that starts a turn.
- Update the directory picker with reusable slot implementations such as `directory.browser`. Custom compositions must follow the upgrade guide to adapt.
- Plugins can provide session-specific inline hints in an empty composer without modifying the draft.
- Add the `dsh-upgrade-plugin` skill for repairing installed plugins that fail to load after an upgrade due to compatibility requirements.
- Desktop builds now support switching update channels: stable, development, and daily.
- Desktop now fetches remote configuration and keeps a persistent local cache, loading the existing snapshot at startup and refreshing it in the background.
- Support Linux desktop x64 AppImage packaging and in-app updates.
- Session logs are no longer sent with model requests to third-party gateways that are not explicitly allowed.
- Unify environment fields across session logs and feedback telemetry, including OS version and architecture, and use batched reporting.

## v0.3.0-alpha.1 (2026-12-11)

### New Features

- Import DeepSeek conversations from your signed-in DeepSeek account and use the built-in Chat mode; see the [Import DeepSeek chats guide](https://deepseek-harness.github.io/deepseek-harness/en/guide/deepseek-chat-import).
- View and manage signed-in devices and their online status in Remote Connection settings.

### Improvements

- Unify how the session panel presents information, with auto-collapse, hover details, and stop actions, and refine the session island's in-progress state.
- Improve code review: comments follow their code lines, review lists support filters, and mobile layouts are more compact.
- Improve the sidebar terminal: hand a taken-over Agent terminal back to the Agent to restore its input control.
- Speed up the home page and plugin pages, session initialization and streaming updates, and workspace file search.
- Speed up listing subagents by avoiding repeated Session log reads.
- Drag a Session from the sidebar onto the composer to insert a reference at the cursor.

### Bug Fixes

- Fix multi-column tables in replies overflowing the message width: they now wrap within the text and scroll horizontally inside the table only when still too wide.
- Fix the error when adding an uncataloged model to a built-in provider that offers multiple protocols; it now explains the reason and points to the custom model API.
- Fix the access mode menu drifting upward or off screen while replies keep streaming.
- Fix local changes in a created worktree counting base-branch commits after the base branch is merged or rebased in.
- Fix Feishu/Lark bots failing to detect and reconnect a half-open connection; QQ bots now also reconnect immediately when a heartbeat is not acknowledged.
- Fix settings forms being unable to save entries whose config is overridden by a home patch. Saving now updates that override, and resetting returns to the value inherited by the current profile.
- Fix the history turn rail staying hidden when there is enough gutter space; it now shows or hides according to the available space.
- Fix corrupted PDF or Office documents stalling rendering on Windows.
- Fix the composer staying locked as Session unavailable after the Host lists a Session again, which required a page reload.
- Update grep and glob so unreadable paths no longer discard matches: return partial results and mark the search incomplete.
- Fix custom Anthropic routes being rejected when tool-list changes invalidate the thinking signature.
- Fix the quote button missing the center of a selection that spans inline code.
- Fix the Plugin management entry in Settings closing the window and navigating to the Plugins page; the entry is removed from Settings, and Plugins remains available from the sidebar.
- Fix live configuration reloads restarting plugins and invalidating SDK handshakes or open Sessions when persona or sandbox settings change.
- Fix typed answers being lost when a question card closes early and edits being lost when a queued message is taken; the lost content is now kept in the composer draft.
- Fix pi-ai routes not estimating image tokens when compacting context or retaining tool results.
- Improve the Connectors page: uninstalled official connectors now open a detail page with an overview and feature previews and can be installed there.
- Fix Desktop Office previews switching to a simplified view after zooming in or widening the side panel.
- Fix run_code timeouts and interruptions not promptly cancelling in-flight tool calls.

### Chores

- Remove the `agent-loop` factory methods and declarative `agents` config; Agent creation and resumption now go through `ctx.agents`, and plugins should follow the upgrade guide.
- Move runtime state management for `dsh-session-projection` into SessionData; affected plugins must follow the upgrade guide.
- Update side conversations (experimental): support renaming, archiving, and other actions, and refine the session panel.
- Update the experimental developer tools: add main-thread stall detection and support configuring its parameters.
- Update Developer tools (experimental): add Slot declarations, registration inspection, and element layout targeting.
- Update Computer Use (experimental): support persisted app authorization choices, refine operation guidance, improve background input, window activity reminders, and app launch, and fix accessibility-tree read failures and recovery after stale connection cleanup.
- Computer Use previews the system window it most recently operated in the current turn as a floating window on desktop.
- Adjust request identification: requests made with a DeepSeek account now carry the client platform and version.
- Make environment fields consistent in session logs and feedback telemetry, including OS version and architecture.
- Remove the per-event reporting option from session-log telemetry, keeping only batched uploads.
- Import MCP servers from Codex and Claude Code.
- Update and adapt the pinned CLI and skill-guide versions for the WeCom, DingTalk, Lark, and Tencent Meeting connectors.
- Add an optional CodeMirror file preview: once enabled, code previews gain in-file search, match navigation, and one-click copy.
- Add an `sdk-preset` profile to the SDK with the same Agent presets as Web and live configuration reloads.
- The PTC runtime can now disable Node APIs, keeping only standard JavaScript capabilities and explicitly bound modules; enable it with `disableNodeApi`.
- Support Linux desktop x64 AppImage packaging and in-app updates.
- Upgrade the pi-ai adapter to 1.9.0 and update the model catalog.

## v0.2.3-alpha.4 (2026-12-05)

### New Features

- Add an experimental session auto-resume plugin. After a restart, it can resume interrupted sessions either automatically or after explicit confirmation.

### Improvements

- The workspace menu now includes Archive all sessions, which archives every unarchived session in the workspace at once.
- Speed up startup and session loading when there are many sessions, retry records, or historical images. The Plugins page also loads faster.
- Improve the smoothness of page interactions: the interface responds faster when switching right-sidebar tabs, opening or closing the session panel, or adjusting the input area.
- The IM QQ bot adapter now parses merged-forward records and attachments, stops adding blank captions to media-only messages, and clarifies why proactive messages were refused.
- Add a Telegram adapter to IM so bot and user accounts can send and receive text, rich text, and media messages, with support for streaming replies.
- IM now supports bot management, letting you create or link Feishu/Lark and QQ bots by scanning a QR code.
- Improve how PTC tools are presented in work details: tool rows use a consistent layout, collapsed program calls summarize subcall activity and count in their title, and Verbose mode shows the code and subcall list directly.
- Reduce texture synchronization overhead for native Office previews on Desktop.
- The model selectors for the DeepSeek account and DeepSeek API providers no longer list Off as a reasoning level.
- Markdown links to directories in reply messages now open the directory in the sidebar.
- When the session panel is collapsed, ongoing work is now shown on the pill using icons, names, counts, and other indicators.
- Improve the visual layout of added and deleted line counts and the review page status bar in Forge.

### Bug Fixes

- Adjust how DeepSeek Messages handles invalid tool arguments: it now retries the request instead of ending the turn immediately.
- Fix plugin popovers being clipped by the edge of the fully open sidebar drawer on narrow screens.
- Fix error diagnostics so nested errors include their stack traces and errors without a stack trace are explicitly marked.
- Fix replies misrendering dollar amounts as math formulas and unclosed `$$` delimiters causing later body text to display incorrectly.
- Fix the Web client getting stuck reconnecting after a dropout on a slow network.
- LiveShare links open faster for viewers.
- Fix the Enable now button being pushed out of view when plugin installation details are expanded.
- Fix spaces and punctuation submitted by some Chinese input methods not reaching the sidebar terminal on mobile devices.
- Fix unhandled async errors in PTC programs that terminated the worker and lost retained variables.
- When a session is resumed or forked, or a persistent PTC program environment is lost, the system recreates variables and object handles before continuing.
- Fix the trajectory page and timeline placing the continued turn before imported turns after resuming an imported conversation.
- Fix submitted answers from Web question cards retaining the Recommended suffix on the selected option.
- Fix the first click on an inactive macOS Desktop workspace window only activating the window instead of also performing the action.
- Fix tool calls cancelled without a message showing `[object Object]`. They now report `tool call aborted`.
- Improve the Forge changes view layout and review experience in narrow sidebars and the desktop app, clarify change request status and creation confirmations, and let reviewers open outdated discussions at the original commit.
- Fix a case where pi-ai routes could misclassify upstream errors relayed by a gateway as non-retryable.
- Fix local subagent settlement notices leaving the parent without a reason when a model request failed or the user stopped the child. The notice now includes the error code and HTTP status, or says that the user stopped the subagent.
- Improve the custom MCP server interface with more prominent delete and add controls and full connection test results.
- Persistent PTC programs can now easily rebuild their environment when the session workspace changes and no longer reuse the old directory permissions.
- Fix local Markdown images not displaying on the LiveShare viewer page.
- Fix the running status row being included when copying an assistant reply. Copying now includes only the reply text.
- Fix the reasoning level for disabling thinking on pi-ai models.
- Fix line breaks typed beside quoted messages in the composer being lost after sending, which merged follow-up text and multiple quote groups into one block.
- Fix being unable to quote the final paragraph of an assistant message when it is selected.
- Fix the context menu actions Copy link address, Copy file path, and Copy folder path failing when DSH is accessed over a LAN HTTP address.
- Fix HTTP streaming requests failing on GET/HEAD when a request body was still attached.

### Chores

- Split the implementation of the `dsh-session` module across SessionStore and SessionData, and deprecate interfaces such as `Session.create`. Custom configurations and extensions must follow the upgrade guide to adapt.
- Developers can now swap out the React implementation loaded by the client.
- Builds can use TypeScript 6, TypeScript 7, or tsrs. TypeScript 6 remains the default.
- Update model provider support by upgrading pi-ai to 1.8.0. Gemini supports the `xhigh` reasoning level, and the model catalog and some request defaults follow upstream changes.
- Desktop now fetches remote configuration and keeps a persistent local cache, loading the existing snapshot at startup and refreshing it in the background.
- Session logs are no longer sent with model requests to third-party gateways that are not explicitly allowed.
- Update the session log reporting format and attributes so each event batch is combined into one record by default.
- Adjust how Cordis generates service access errors. Plugins that handle these error stacks should follow the upgrade guide to adapt.
- Update Cordis event dispatch: `ctx.emit()` now runs every listener, then throws synchronous errors together as an `AggregateError`, while asynchronous rejections are logged against their own listeners. Affected plugins should consult the upgrade guides to review their error handling.
- Update HMR to read plugins only from evaluated modules.
- Add the `dsh-upgrade-plugin` skill for repairing installed plugins that fail to load after an upgrade due to compatibility requirements.
- Side conversations (experimental) can now branch from the main session's current progress and be reopened from the session panel to show their own content. Nesting is no longer supported.
- The native Computer Use helper now ships with release artifacts and has a smaller distribution size.
- Improve how Computer Use handles keyboard, mouse, and window control. It supports background keyboard and mouse input, does not request control of the system mouse or keyboard by default, and can suppress action commands while the user is operating the computer.
- Improve how Computer Use handles windows across multiple desktops and windows that are minimized or obscured, and update its app authorization protocol.
- Computer Use actions in the chat history now have readable labels and icons, and successful screenshots can be expanded to view the captured image.
- Adjust the model catalog and default-model initialization interfaces.
- Tool definitions now accept an optional `environment` declaration that describes how a tool relates to the execution machine.
- Add a user-actions extension slot so plugins can add actions to the user message that starts a turn.
- Update the directory picker with reusable slot implementations such as `directory.browser`. Custom compositions must follow the upgrade guide to adapt.
- Move message feedback handling into a session projection.
- Desktop update settings now offer stable, develop, and nightly channels.
- Implement the foundational capabilities of the Environment plugin, enabling file reads and writes, search, shell commands, and programmatic calls to run on a remote host over SSH under the sandbox policy.

## v0.2.3-alpha.3 (2026-11-28)

### New Features

- Voice input now supports DeepSeek cloud transcription.
- The experimental Read aloud plugin uses DeepSeek text-to-speech to read completed assistant replies aloud.
- An experimental Desktop plugin adds native previews for Office documents. Preview documents in the sidebar or a floating window, zoom in or out, select content, or present slides in full screen.
- An experimental instant messaging plugin lets you give an agent tasks and receive replies in group chats and direct messages.
- The new Connectors tab on the Plugins page lets you manage official connectors and add and test custom MCP servers. You can also install official connectors from recommendation cards.

### Improvements

- Chat and Trajectory show system instruction updates by source. Trajectory also shows the prompt in effect and which tools were added or removed.
- Subagent chats now let you switch models and attach images, with the same send and stop controls as the main chat.
- You can now expand directory links that point outside the workspace and browse their contents in the file tree. Write permissions are unchanged.
- With worktree support enabled, sessions rooted in a linked Git worktree can stage and commit changes in workspace-write mode.
- Review GitHub pull requests and GitLab merge requests in one place, stage or restore local files, and inspect changes in other worktrees.
- Delivery and model-retry rows now share the display and Inspect actions of tool rows. Retry records can open the corresponding request directly in Trajectory.
- PTC calls are easier to browse in session views.
- The experimental Timeline shows more of each report summary and lets you open child reports directly. Pause and resume controls show when a request is awaiting confirmation.
- Opt in to reminders that prompt the agent to review unfinished tasks after a configurable number of assistant messages without a list update.
- Copy the current session ID from the session header’s More menu.
- The macOS desktop sidebar uses an opaque background in fullscreen while retaining frosted glass in windowed mode.
- Use `@` in chat to find and reference installed plugins, so the agent can see their versions, install locations, and whether they’re enabled.
- During a manual plugin refresh, the Refresh button shows how many plugins have been checked for updates out of the total.
- General settings are grouped by purpose. In model settings, drag to reorder models or use dedicated controls to replace or clear API keys.

### Bug Fixes

- Fix pending messages being lost after unexpected errors before a step starts.
- Keep completed work visible in the step summary while the agent thinks about what to do next.
- Fix false repeated-call reminders while the agent waits for a subagent, a background job, or a user response.
- Tool calls that request fewer sandbox permissions now use their current permissions instead of being rejected. Requests for broader access still require approval.
- Fix statistics and context usage panels drifting out of place while a response streams.
- Fix the sidebar losing its selection when viewing a subagent session.
- Fix an intermittent SDK startup check timeout on some Linux systems caused by the CLI hanging after printing its version.
- Fix remote MCP tools remaining unavailable after their Streamable HTTP session expires.
- Fix missing system-reminder markers on injected time readings.
- Error messages now explain why operations such as sending a message or searching workspace files failed.
- If blocked build scripts prevent a plugin update, you can approve those scripts and retry from the update dialog.
- Fix QR sign-in getting stuck on the login page when Web is launched from source.
- Fix duplicate Zod installations when installing DSH with npm, reducing disk usage.
- Fix overflowing retry buttons and repeated loading errors on the Plugins page, and prevent switches briefly returning to their old clickable state after an operation.
- Fix sidebar row actions appearing and truncating the title when a menu is opened from the session header.
- Fix forks created in this browser appearing at the bottom of manually ordered lists. New forks are placed above their source session.
- Fix spacing around chat bubbles and between rows of preview images, as well as empty space and misaligned scrollbars beside wide tables.
- Fix scroll-position jumps when loading earlier turns in the experimental Statistics view. Display preferences are remembered in the browser.
- Fix pi-ai incorrectly treating invalid tool arguments as a non-retryable error.
- Fix the default model and reasoning effort for new sessions being reset when signing back in with only a DeepSeek account.
- Fix LiveShare owner sign-in on Desktop. If a share disconnects, you can reconnect it without creating a new link, as long as the original link is still valid.

### Chores

- File editing mode now uses `apply_patch`.
- The Web and Desktop clients now use React 19. Update affected dependencies and types for compatibility.
- Web plugins can enable experimental JavaScript and style isolation per package. Update selectors that depend on the old slot DOM hierarchy and adjust code that uses the changed global hooks.
- `ui-slots`, `ui-primitives`, and `ui-dockkit` are now plugins, and the Web client supports loading chunks within a package. See the migration guide for details.
- Computer Use can list installed and running apps separately, request new instances, and report UI changes on demand. Cross-session authorization and permission prompts have also been improved.
- Plugins now load from the dependency paths declared by their bundles, preventing startup failures when another plugin brings in a package with the same name.
- Deployments can add pi-ai model routes without replacing user configuration. Both appear in model settings.
- The default SDK profile includes `cordis_inspect` for host inspection and connects to MCP servers configured directly or registered by plugins. `sdk-minimal` is unchanged.
- OpenTelemetry reporting now supports configurable batch delivery.
- Update the plugin development guidance to require progress bars for long operations that users wait for or monitor.
- Add `writeBytes` to the filesystem API to write bytes unchanged locally, in a sandbox, or over SSH.
- Office tools are now named `document_*`. PDF rendering supports backend selection and prefers Poppler when available; Linux builds use native LibreOffice binaries instead of WASM.
- Workspace change recording now times out each Git command after 3 seconds by default, reducing delays to tool calls. Timed-out recording skips that turn’s change cards.
- MCP servers can be added, removed, and toggled as individual plugin entries.
- Plugins can submit observations to existing automation tasks, where the data is delivered alongside the saved task instruction.
- Native DeepSeek inference requests identify subagents and their immediate parent sessions in HTTP headers.
- Experimental execution-environment APIs let plugins select a local or SSH environment for each function call and callback. Execution uses the environment’s permissions.
- Tool extensibility now uses composable Native and PTC registries instead of tool executors. Custom plugins and configurations need to migrate to the new APIs.
- Clarify PTC instructions: inspecting a tool result directly displays the text returned by that tool call.
- The optional SQLite session store supports SQL event queries, call statistics, and archiving idle sessions.
- When launched from source, the main process saves a heap snapshot as it nears its heap limit and a diagnostic report on fatal errors.
- Adjust the desktop app’s default update-channel settings.
- Install the experimental Sidechat plugin from the command line, then use `/side` to fork the current conversation and continue the fork in the right sidebar.

## v0.2.3-alpha.2 (2026-11-22)

### Chores

- DSH now requires Node.js 24.22.3 or later in the 24.x series, or 26.13.1 or later.

## v0.2.3-alpha.1 (2026-11-22)

### New Features

- The plugin market can add Git repositories, including private ones, as plugin sources.
- Add an experimental Timeline plugin for agent task trees, blockers, and progress reports, with a clickable progress strip and an option for task and report language to follow the chat.
- Add a code review page for GitHub pull requests involving you, with descriptions, change views, and in-page collaboration with an agent.
- Plugins can now extend code review with custom views, line annotations, and actions in the toolbar, file menu, and comment box. You can also review and merge GitLab merge requests.
- Add a session status area for the working directory, change requests, subagents, tasks, and plugin status. It can dock in narrower windows and supports drag-to-reorder sections.
- Add read/unread status for sessions, mark finished sessions unread, and switch the status from the session menu or a keyboard shortcut; improve returning to recent sessions while preserving sidebar state.
- Sign in remotely in Web connection mode with a dedicated sign-in link or device pairing. Plugins can register authentication providers through a standard connection API.
- Manage connector accounts from the Plugins page with MCP OAuth authorization and automatic credential refresh; CLI application plugins share account management and upstream skill downloads.
- Add optional connector plugins for Linear, Notion, Tencent Docs, Feishu, WeCom, Tencent Meeting, and DingTalk. Connect or authorize them on the Plugins page to use their services in chat.

### Improvements

- The agent team toggle in the model menu opens a settings pane with the switch and its cost explanation.
- Fix subagent model selection and message-source identification, apply authorization settings promptly, and improve result reporting and notifications of key findings.
- Improve reading and creating subagent and branched sessions, with a divider between inherited history and new messages.
- Session lists and @-reference candidates load faster.
- Improve fuzzy and cross-language matching in search lists (for example, cpt finds /compact), and add name and path search to the workspace picker for new sessions.
- Improve automation task recommendations, deletion dialogs, and session indicators, and add a Weekly review recommendation.
- DeepSeek image uploads run concurrently and retry when rate limited.
- web_fetch shows readable causes and suggested actions for network failures.
- Improve code review with compact, collapsible change request lists, more timely GitHub PR status updates, and clearer diffs. Worktrees support custom branch names and remote base branches and are created after the first message is sent.
- Make streaming output, turn navigation, and sidebar resizing more responsive in long conversations, and reduce stalls from large Markdown tables and lists in chat and document previews.
- Improve interface display and list interactions with consistent icons, alignment, and spacing, improved sidebar scrolling and drag-and-drop ordering, and fixes for display issues.
- The /office command now covers Word, PowerPoint, and Excel. Migrate old format-specific commands and custom settings. Office guidance also explains how to work with existing PDFs using pypdf, included with Python.
- Preview manual or automatic compaction summaries in the right sidebar from the compaction entry in the conversation.
- Open Settings from the desktop application menu and see its current shortcut when it uses a single key combination.
- Press ↑ in an empty composer to recall sent text from this conversation, then use ↑ or ↓ to browse it without overwriting a draft you are editing.
- Add “Add to chat” to file context menus to insert a reference and keep editing without sending the message.
- Drag another regular session from the list into the right sidebar to continue chatting without leaving the current session.
- Customize reasoning levels for built-in catalog models in Model settings, or turn customization off to use the catalog defaults.
- Improve shared sessions across features, so viewers can take part in more of the session.

### Bug Fixes

- Fix sessions getting stuck after switching models when the first request overflows the context; recovery and /compact summarize with the model that last answered.
- Fix repeated long waits when the DeepSeek image upload service is unresponsive and prevent cancelled uploads from shutting down the runtime.
- Fix restoring older sessions in single-file runtimes such as the Python wheel.
- Pull requests touched by gh or git push inside PTC programs now appear in the code review panel.
- On macOS, Home and End in the composer move to the start or end of the line instead of scrolling.
- Fix copy buttons doing nothing when the browser refuses clipboard writes.
- Fix input freezes and an unresponsive close button when dragging the Windows installer at completion, and fix leftover system registrations and unreported cleanup failures after uninstalling.
- Fix Open in app failing to launch VS Code, Cursor, and other Electron editors on Windows desktop.
- Fix Cmd+W not closing the desktop window while the usage or top-up page is open.
- Fix schedule clocks appearing on sessions that only created or edited a task.
- Fix draft attachments being lost when switching sessions; uploads and image previews are retained.
- Correct plugin management restart guidance: changes already in effect do not require a restart.
- Fix nonexistent @ paths being displayed as file references.
- Fix experimental personalized pages failing to be created in the background.
- Fix excessive memory retention after read and glob process large files or result sets.
- Keep newly created file references and tabs pointing to the same files when a session changes directories; plugins that expect relative addresses from fileAddressFor must adapt.
- Clarify why team task claims fail and stop reporting write-scope overlaps for completed or deleted tasks.
- Fix generic Web app install icons appearing square by adding transparent rounded corners.
- Fix missing entries in desktop diagnostic operation history when distinct log files are mistaken for duplicates or Windows temporarily cannot open a file.
- Fix characters getting out of order or the cursor moving to the wrong position when typing an @ path.
- Resize oversized images to fit dimension and byte limits before sending them to models connected through pi, without changing the original attachments. See the upgrade guide for custom image settings.
- Fix the Web app becoming inaccessible when old sign-in state accumulates across different ports on the same host.
- Fix the model picker closing unexpectedly when you click a group heading or blank space.

### Chores

- Update system instructions incrementally by source and rebuild them after compaction. SDK user prompts accept a per-message time zone and fall back to the runtime time zone when available; custom integrations must follow the upgrade guide.
- Sync Cordis Core to 4.0.0-rc.12 and update Loader and Include; adjust related APIs, YAML parsing, and configuration validation, requiring plugins and custom configurations to follow the upgrade guide.
- Consolidate Creative mode's Cordis inspection tools into cordis_inspect, enable it by default in Standard mode, and support querying the running DSH version.
- Support Cordis plugin configuration on the frontend as well as the backend, with live synchronization for volatile fields.
- With HMR enabled, edits to --patch overlay files apply without a restart.
- Reorganize plugin settings and enable/disable controls. Open plugin settings directly from the Plugins page; the Built-in plugins entry in Settings now opens plugin management.
- Computer Use unifies approval for system keyboard and mouse input on macOS, adds experimental Windows support, and improves reliability and setup guidance.
- Computer Use can be served to external harnesses as an MCP server through cua-mcp, and cua_run_code is available by default in Standard mode and in SDK, headless, and similar integrations.
- Node PTC now retains variables across calls by default and allows redeclaring them. Use inspect to display text, images, and tool results; oversized output is truncated, and Python PTC is no longer supported.
- Tool failures carry structured error names and codes; some existing codes are renamed (see the upgrade guide).
- Standardize module export entries: remove test-only exports and obsolete subpaths; import types from /types or the package root.
- Session status moves to dsh-client-ui-session-status; plugins reading it must add it to inject.
- Adjust the client plugin bundle layout: the framework installs stylesheets at mount time, and CSS Modules class names change format.
- Keep file views and workspace-write scope aligned with session cwd; Git writes in worktrees require additional authorization. Remove working_directory and delegation cwd parameters, switch worktrees to enter_worktree / exit_worktree, and restore old sessions in their original project.
- The personalized recommendations plugin is enabled by default, and recommendations appear directly in the agent’s replies.
- Restore enable/disable controls and access to details for the experimental persistent terminal plugin; it remains disabled by default after installation.
- Adjust session storage with an experimental SQLite backend that requires manual configuration; JSONL remains the default.
- The API-key provider is now labeled DeepSeek API to distinguish it from the DeepSeek account provider. Model, search, and web-fetch requests use ctx.deepseekAuth for authorization; custom compositions and related plugins must follow the upgrade guide.
- Adjust branched-session creation APIs: custom fork calls must supply both the full history and parentSource.
- Add optional read-only tools for listing workspaces and sessions. Web also offers an opt-in tool for agents to send text on request to other regular sessions in the same runtime, including across workspaces.
- SDK session resume accepts a permissionMode that overrides stored permissions.
- Adjust list_agents to report occupied slots, the concurrency limit, and subagent tree members; callers using structured results must now read members from agents.
- Plugins can provide session-specific inline hints in an empty composer without modifying the draft.
- Add an optional on-demand MCP tool loading mode to reduce context usage in model requests.

## v0.2.2-rc.5 (2026-11-18)

### Improvements

- DeepSeek models use DeepSeek server-side search with no per-search charge; other models default to DeepSeek Search API.
