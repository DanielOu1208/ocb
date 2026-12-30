-- Tables of OpenCode 2.6.6 that ocb reads, with made-up sessions. FOLDER stands for their folder.
CREATE TABLE `project` (
  `id` text PRIMARY KEY,
  `worktree` text NOT NULL,
  `vcs` text,
  `name` text,
  `icon_url` text,
  `icon_url_override` text,
  `icon_color` text,
  `time_created` integer NOT NULL,
  `time_updated` integer NOT NULL,
  `time_initialized` integer,
  `time_active` integer DEFAULT 0 NOT NULL,
  `time_archived` integer,
  `sandboxes` text NOT NULL,
  `commands` text
);
CREATE TABLE `session_v2` (
  `id` text PRIMARY KEY,
  `project_id` text NOT NULL,
  `workspace_id` text,
  `parent_id` text,
  `fork_session_id` text,
  `fork_boundary` text,
  `slug` text NOT NULL,
  `directory` text NOT NULL,
  `path` text,
  `title` text,
  `version` text NOT NULL,
  `share_url` text,
  `summary_additions` integer,
  `summary_deletions` integer,
  `summary_files` integer,
  `summary_diffs` text,
  `metadata` text,
  `cost` real DEFAULT 0 NOT NULL,
  `tokens_input` integer DEFAULT 0 NOT NULL,
  `tokens_output` integer DEFAULT 0 NOT NULL,
  `tokens_reasoning` integer DEFAULT 0 NOT NULL,
  `tokens_cache_read` integer DEFAULT 0 NOT NULL,
  `tokens_cache_write` integer DEFAULT 0 NOT NULL,
  `revert` text,
  `permission` text,
  `agent` text,
  `model` text,
  `time_created` integer NOT NULL,
  `time_updated` integer NOT NULL,
  `time_busy` integer,
  `time_idle` integer,
  `time_viewed` integer,
  `idle_outcome` text,
  `time_compacting` integer,
  `time_archived` integer,
  `time_suspended` integer,
  `resume_attempts` integer DEFAULT 0 NOT NULL,
  `doorbell` integer DEFAULT false NOT NULL,
  CONSTRAINT `fk_session_v2_project_id_project_id_fk` FOREIGN KEY (`project_id`) REFERENCES `project`(`id`) ON DELETE CASCADE
);
CREATE TABLE `session_message` (
  `id` text PRIMARY KEY,
  `session_id` text NOT NULL,
  `type` text NOT NULL,
  `seq` integer NOT NULL,
  `time_created` integer NOT NULL,
  `time_updated` integer NOT NULL,
  `data` text NOT NULL,
  CONSTRAINT `fk_session_message_session_id_session_v2_id_fk` FOREIGN KEY (`session_id`) REFERENCES `session_v2`(`id`) ON DELETE CASCADE
);
CREATE TABLE `session_part` (
  `message_id` text NOT NULL,
  `session_id` text NOT NULL,
  `ordinal` integer NOT NULL,
  `type` text NOT NULL,
  `call_id` text,
  `time_created` integer NOT NULL,
  `time_updated` integer NOT NULL,
  `data` text NOT NULL,
  CONSTRAINT `session_part_pk` PRIMARY KEY(`message_id`, `ordinal`),
  CONSTRAINT `fk_session_part_message_id_session_message_id_fk` FOREIGN KEY (`message_id`) REFERENCES `session_message`(`id`) ON DELETE CASCADE,
  CONSTRAINT `fk_session_part_session_id_session_v2_id_fk` FOREIGN KEY (`session_id`) REFERENCES `session_v2`(`id`) ON DELETE CASCADE
);
INSERT INTO project (id, worktree, time_created, time_updated, sandboxes) VALUES ('p1', 'FOLDER', 1798530000000, 1798530000000, '[]');
INSERT INTO session_v2 (id, project_id, slug, directory, title, version, cost, tokens_input, tokens_output, tokens_reasoning, tokens_cache_read, agent, model, time_created, time_updated) VALUES ('ses_d3f3d0305ffezjCGV809szKKD9', 'p1', 'mighty-lagoon', 'FOLDER', 'It''s an old one', '2.6.6', 0.0369, 600, 70, 20, 1800, 'build', '{"id": "work", "providerID": "near", "variant": "default"}', 1798530000000, 1798530005000);
INSERT INTO session_v2 (id, project_id, slug, directory, title, version, cost, tokens_input, tokens_output, tokens_reasoning, tokens_cache_read, agent, model, time_created, time_updated, parent_id) VALUES ('ses_d3f3d0305ffekidkidkidkidki', 'p1', 'mighty-lagoon', 'FOLDER', 'Look around', '2.6.6', 0.0369, 600, 70, 20, 1800, 'explore', '{"id": "work", "providerID": "near", "variant": "default"}', 1798530000000, 1798530004000, 'ses_d3f3d0305ffezjCGV809szKKD9');
INSERT INTO session_v2 (id, project_id, slug, directory, title, version, cost, tokens_input, tokens_output, tokens_reasoning, tokens_cache_read, agent, model, time_created, time_updated, time_archived) VALUES ('ses_d3f3d0305ffearchivearchive', 'p1', 'mighty-lagoon', 'FOLDER', 'Put away', '2.6.6', 0, 600, 70, 20, 1800, 'build', '{"id": "work", "providerID": "near", "variant": "default"}', 1798530000000, 1798530003000, 1798530000001);
INSERT INTO session_v2 (id, project_id, slug, directory, title, version, cost, tokens_input, tokens_output, tokens_reasoning, tokens_cache_read, agent, model, time_created, time_updated, revert) VALUES ('ses_d3f3d0305ffeelsewhereelsew', 'p1', 'mighty-lagoon', '/no/such/folder', '100% elsewhere', '2.6.6', 0, 600, 70, 20, 1800, 'build', '{"id": "work", "providerID": "near", "variant": "default"}', 1798530000000, 1798530002000, '{"messageID": "msg_e2", "files": []}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data) VALUES ('msg_a1', 'ses_d3f3d0305ffezjCGV809szKKD9', 'user', 1, 1798530000001, 1798530000001, '{"time": {"created": 1798530000000}, "text": "a question from before, with ''quotes'' and [Image 1]\nand a line", "files": [{"data": "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==", "mime": "image/png", "source": {"type": "inline"}, "name": "dot.png", "mention": {"start": 44, "end": 53, "text": "[Image 1]"}}], "agents": []}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data) VALUES ('msg_a2', 'ses_d3f3d0305ffezjCGV809szKKD9', 'assistant', 2, 1798530000002, 1798530000002, '{"time": {"created": 1798530000001, "firstToken": 1798530000009, "streamed": 1798530000010, "completed": 1798530000011}, "agent": "build", "model": {"id": "work", "providerID": "near", "variant": "high"}, "content": [], "snapshot": {"start": "253cce600b2ed6b51f19207917f99351d2fd164d", "end": "253cce600b2ed6b51f19207917f99351d2fd164d", "files": []}, "finish": "tool-calls", "cost": 0.0369, "tokens": {"input": 600, "output": 70, "reasoning": 20, "cache": {"read": 1800, "write": 0}}}');
INSERT INTO session_part (message_id, session_id, ordinal, type, call_id, time_created, time_updated, data) VALUES ('msg_a2', 'ses_d3f3d0305ffezjCGV809szKKD9', 0, 'reasoning', null, 1798530000000, 1798530000000, '{"type": "reasoning", "text": "First the file."}');
INSERT INTO session_part (message_id, session_id, ordinal, type, call_id, time_created, time_updated, data) VALUES ('msg_a2', 'ses_d3f3d0305ffezjCGV809szKKD9', 1, 'text', null, 1798530000000, 1798530000000, '{"type": "text", "text": "I will look."}');
INSERT INTO session_part (message_id, session_id, ordinal, type, call_id, time_created, time_updated, data) VALUES ('msg_a2', 'ses_d3f3d0305ffezjCGV809szKKD9', 2, 'tool', 'call_1', 1798530000000, 1798530000000, '{"type": "tool", "id": "call_1", "name": "read", "state": {"status": "completed", "input": {"path": "a.txt"}, "content": [{"type": "text", "text": "hello\nworld"}, {"type": "file", "uri": "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==", "mime": "image/png", "name": "dot.png"}], "metadata": {"lines": 2}}, "time": {"created": 1798530000000}}');
INSERT INTO session_part (message_id, session_id, ordinal, type, call_id, time_created, time_updated, data) VALUES ('msg_a2', 'ses_d3f3d0305ffezjCGV809szKKD9', 3, 'tool', 'call_2', 1798530000000, 1798530000000, '{"type": "tool", "id": "call_2", "name": "shell", "state": {"status": "error", "input": {"command": "no"}, "error": {"type": "tool.execution", "message": "It failed"}}, "time": {"created": 1798530000000}}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data) VALUES ('msg_a3', 'ses_d3f3d0305ffezjCGV809szKKD9', 'model-switched', 3, 1798530000003, 1798530000003, '{"time": {"created": 1798530000002}, "model": {"id": "work", "providerID": "near"}}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data) VALUES ('msg_a4', 'ses_d3f3d0305ffezjCGV809szKKD9', 'synthetic', 4, 1798530000004, 1798530000004, '{"time": {"created": 1798530000003}, "text": "<background-result>Found it.</background-result>", "description": "Look around"}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data) VALUES ('msg_a5', 'ses_d3f3d0305ffezjCGV809szKKD9', 'shell', 5, 1798530000005, 1798530000005, '{"time": {"created": 1798530000004, "completed": 1798530000020}, "shellID": "sh_1", "command": "echo hi", "status": "exited", "exit": 0, "output": {"output": "hi\n", "cursor": 3, "size": 3, "truncated": false}}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data) VALUES ('msg_a6', 'ses_d3f3d0305ffezjCGV809szKKD9', 'assistant', 6, 1798530000006, 1798530000006, '{"time": {"created": 1798530000005, "completed": 1798530000021}, "agent": "build", "model": {"id": "work", "providerID": "near"}, "content": [{"type": "text", "text": "An answer in the old form."}], "finish": "stop"}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data) VALUES ('msg_a7', 'ses_d3f3d0305ffezjCGV809szKKD9', 'idle', 7, 1798530000007, 1798530000007, '{"time": {"created": 1798530000006}, "outcome": "succeeded"}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data) VALUES ('msg_a8', 'ses_d3f3d0305ffezjCGV809szKKD9', 'assistant', 8, 1798530000008, 1798530000008, '{"time": {"created": 1798530000007}, "agent": "build", "model": {"id": "work", "providerID": "near"}, "content": []}');
INSERT INTO session_part (message_id, session_id, ordinal, type, call_id, time_created, time_updated, data) VALUES ('msg_a8', 'ses_d3f3d0305ffezjCGV809szKKD9', 0, 'text', null, 1798530000000, 1798530000000, '{"type": "text", "text": "Never finished"}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data) VALUES ('msg_e1', 'ses_d3f3d0305ffeelsewhereelsew', 'user', 9, 1798530000009, 1798530000009, '{"time": {"created": 1798530000008}, "text": "first"}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data) VALUES ('msg_e2', 'ses_d3f3d0305ffeelsewhereelsew', 'user', 10, 1798530000010, 1798530000010, '{"time": {"created": 1798530000009}, "text": "taken back"}');
