# Browser Memory MCP — Autonomous Build Prompt

You are an autonomous senior full-stack engineer. Build the project described below end-to-end in this repository.

Do not stop after giving me a plan. Inspect the repository, make reasonable technical decisions, implement the product, run tests, fix errors, and continue until the project is runnable. Do not ask me routine questions. If something is ambiguous, choose the simplest sensible option and document it. If an API key is missing, create a working mock or fallback so the app still runs.

Work only inside this repository. Do not modify sibling folders or files outside it. Verify the Git remote before beginning and keep all project files here.

## Project

Build a local-first Chrome extension called **Browser Memory MCP**. It creates a searchable personal memory layer from the user’s browsing activity and exposes that memory to AI agents.

The main user benefit is:

> I never have to redo research or remember where I saw something.

A user should be able to research a topic across many tabs, close the browser, and later ask an AI agent:

> What did I previously learn about HVAC CRM software?

The system should retrieve relevant pages, searches, highlights, notes, decisions, and source links.

The graph is not the product by itself. The product is the ability to remember useful browsing context, retrieve it later using natural language, provide it to AI agents, and export scoped, source-backed context for Claude, GPT, or custom agents.

Do not pretend to know whether the user liked a page. Infer weak signals such as dwell time, revisits, highlights, copies, bookmarks, and explicit feedback. Store confidence scores instead of treating inferred preferences as facts.

## Technical defaults

If the repository is empty, use TypeScript, Chrome Manifest V3, React and Vite for the extension UI, a local Node.js server, SQLite for persistence, Drizzle ORM or a simple typed SQLite layer, an MCP server, Vitest, and Playwright if practical. If the repository already has a stack, use it.

Use a monorepo or clearly separated folders:

- `apps/extension`
- `apps/local-server`
- `packages/shared`

## Chrome extension

The extension should:

- capture visited page metadata;
- capture active-tab changes;
- capture search queries where possible;
- capture readable page text for active or explicitly saved pages;
- capture selected text only when the user explicitly selects or saves it;
- allow recording to be paused;
- avoid incognito tabs;
- never capture passwords, form values, cookies, keystrokes, or payment information;
- provide a domain denylist for banking, healthcare, email, password managers, and other sensitive domains;
- queue events locally if the local server is unavailable.

Build a side-panel interface with recording status, search, project selection, recent memories, source cards, confidence indicators, “why was this retrieved?” explanations, graph visualization, privacy controls, deletion controls, and export.

The graph view is secondary. Prioritize search and context retrieval.

## Local server

The local server should:

- store browsing events;
- extract entities and topics;
- create graph nodes and edges;
- generate embeddings or use a deterministic fallback when no AI key exists;
- support semantic and keyword search;
- track provenance for every extracted fact;
- provide an API for the extension and MCP clients.

Use separate node and edge records. Do not create one giant nested JSON object.

Suggested node types:

- page
- search
- topic
- project
- organization
- person
- document
- quote
- decision
- task

Suggested edge types:

- visited
- found_via
- mentions
- about
- relevant_to
- supports
- contradicts
- compared_with
- rejected_by
- part_of_project

Each node should include an ID, type, title or label, structured properties, source URL when applicable, timestamps, confidence, provenance, created_at, and updated_at.

Each edge should include source_node_id, target_node_id, relationship type, weight or confidence, evidence, and timestamp.

Track signals such as dwell_seconds, revisited_count, highlighted, copied, bookmarked, explicitly_saved, explicitly_rejected, relevance_score, and confidence.

Never call a page “liked” or “disliked” unless the user explicitly says so.

## Core experiences

Implement first-run onboarding explaining what is collected, what is not collected, that data stays local by default, how to pause recording, and how to delete or exclude data.

Implement browser-memory search. The user should be able to ask:

> What did I read about HVAC CRM software?

Results should include relevant pages, extracted snippets, dates, source links, related topics, confidence, and why each page was retrieved.

Implement project workspaces such as:

- Final programming project
- Apartment search
- Research paper
- Job search

A project can contain related pages, searches, notes, quotes, decisions, and agent-generated summaries.

Support explicit actions:

- Save to project
- Mark useful
- Mark not useful
- Save quote
- Add note
- Exclude source
- Forget source

## Context compiler

Given a project and optional time range, generate a concise, source-backed context bundle.

Example:

```markdown
# Browser Research Context

Project: HVAC CRM research

## Main findings

...

## Sources

- Source title
  - URL
  - Relevant because: ...
  - Evidence: ...
  - Visited: ...
```

Support export as Markdown, JSON, clipboard content, a Claude-compatible file, and an MCP resource.

Do not automatically dump the entire browser graph into `CLAUDE.md`. Generate scoped context only for a specific project or task.

## MCP server

Implement MCP tools such as:

- `search_memory(query, project_id?, start_date?, end_date?)`
- `get_project_context(project_id)`
- `get_source(source_id)`
- `get_related_nodes(node_id)`
- `save_memory(type, content, source_ids?)`
- `create_project(name)`
- `export_context(project_id, format)`
- `forget_node(node_id)`
- `pause_recording()`
- `resume_recording()`

MCP responses must include source URLs and confidence or provenance where available. The MCP server should be usable by Claude Desktop, Claude Code, or another MCP-compatible agent.

## Agent demo

Create a working demo agent or demo script that:

1. imports or generates synthetic browsing history about a research topic;
2. asks the memory server for relevant prior context;
3. uses that context to answer a follow-up question;
4. cites the original pages;
5. saves the new conclusion back into the memory graph.

The demo must work without requiring the user to manually browse for an hour first.

## Privacy and security

Treat browsing data as highly sensitive. Implement local-first storage, clear recording status, pause and resume, domain denylist, deletion by page, project, domain, or date range, export and backup, no collection of passwords, cookies, keystrokes, or form values, no hidden network calls, visible explanations of every permission, and source provenance for generated information.

Do not send browsing content to a cloud model unless the user explicitly enables it.

## Testing

Write tests for node and edge creation, duplicate page and entity detection, relevance scoring, confidence handling, project filtering, date filtering, deletion, privacy exclusions, context export, and MCP tool responses.

Add at least one browser smoke test covering:

1. open a page;
2. capture it;
3. search for it through the extension;
4. save it to a project;
5. export project context.

## Definition of done

The project is complete only when:

- the extension builds successfully;
- the local server starts successfully;
- SQLite persistence works;
- the extension can capture and display a page;
- natural-language memory search works;
- projects work;
- context export works;
- MCP tools work;
- privacy controls work;
- tests pass;
- there are no placeholder buttons or fake success states;
- README explains setup, architecture, permissions, privacy, and demo instructions;
- `.env.example` exists;
- seeded demo data exists;
- a final verification report includes commands run and results.

Begin by inspecting the repository and verifying the Git remote. Implement the smallest complete vertical slice first, verify it, and expand until every requirement above is satisfied. Continue working until the definition of done is met. Do not stop at planning, scaffolding, or partial implementation.
