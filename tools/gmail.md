# Gmail (personal Google accounts): available tools

Google's own MCP server (`https://gmailmcp.googleapis.com/mcp/v1self`), not ours: nothing to filter here,
and its tool list only shows after sign-in, so `tools-doc.sh` cannot generate this file. Written down from
a coworker's own listing on 6 December 2026: **25 tools**, by group (Google's exact names not recorded).

| Group | Tools | Changes |
|---|---|---|
| Drafts | create, update, list, read drafts | yes (create, update) |
| Mail | search threads, read threads, read messages | |
| Labels | list, create, update labels; add or remove labels on threads and messages; update a message's labels | yes |
| Trash | move threads or messages to trash, restore them | yes |
| Spam | mark threads or messages as spam, undo | yes |
| Filters | create and list filters | yes (create) |

There is **no send tool**: the coworker writes a draft, a person sends it from Gmail.

## What really limits it: the scopes of our Google client

The tools above are what Google's server offers; what a call may do is decided by the OAuth scopes of the
client in [docs/gmail-setup.md](../docs/gmail-setup.md). That client asks for `gmail.readonly` and `gmail.compose` only. Labels, trash and
spam need `gmail.modify`, and filters need `gmail.settings.basic`, so with those two scopes Google should
refuse them even though they are listed (not yet tested). Keep it that way: a filter keeps running unseen
after the conversation (archive, trash, mark read), the same reason Outlook rules are read-only here.
Check the client's Data access page lists no more than those two scopes.
