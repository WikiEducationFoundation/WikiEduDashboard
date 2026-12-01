# Screen reader specs

Specs tagged `:screen_reader` drive Orca, a real screen reader, and assert on
what it says. Run them with `bin/screen-reader-spec <spec_file>`; every other
run, CI included, leaves them out. The header of `bin/screen-reader-spec` lists
the packages they need (Linux, Orca 49 or later; tested with 51.1).

The helpers are in `spec/support/screen_reader.rb`. Each returns what Orca said
in response, as an array of utterances:

- `move_screen_reader_to(selector)` puts Orca's reading position at an element.
- `screen_reader_next_word`, `screen_reader_next_line` and
  `screen_reader_say_all` run Orca's own reading commands.
- `press('Tab')` and `type_text('...')` send real X key events, which Orca
  hears and echoes. WebDriver's `send_keys` bypasses the X server, so Orca
  never hears those keys.
- `screen_reader_speech_during { ... }` returns what Orca said while a block ran.
- `screen_reader_settle` waits for speech to stop and discards it, so the next
  helper returns only what the next action caused.

In the specs so far, Orca has followed a focus change made by a script only
after some real input. Call `move_screen_reader_to` (which presses Shift) or
`press` before moving focus with `execute_script`.

The helpers wait on a monotonic clock, so they work inside `travel_to` and
`freeze_time`.

## Working out why Orca says something

**Strip it down to a static page.** Save the relevant markup as a static HTML
page and `visit` it (as a `data:` or `file://` URL) in a `:screen_reader`
example. Then add the page's attributes, CSS and scripts back one at a time
until the problem returns. That tells you whether the cause is the app's markup
or how Orca and Chrome handle that kind of content.
`spec/features/screen_reader_harness_spec.rb` visits a `data:` URL.

**Read Orca's debug log.** `tmp/screen_reader/orca.log` records Orca's
decisions, not only its speech. Lines like these show what Orca included in a
line, what it left out and why:

- `WEB: _get_line_contents_at_offset`
- `WEB: Excluding [button: 'Close' …] from line contents: different block ancestor`
- `WEB: Generating speech for …`
- `Rect of …`

**Check whether Chrome exposes the element at all.** Ask Chrome for its
accessibility node over CDP, without Orca:

```ruby
browser = page.driver.browser
dom = browser.execute_cdp('DOM.getDocument', depth: -1)
node_id = browser.execute_cdp('DOM.querySelector', nodeId: dom['root']['nodeId'],
                                                   selector: 'i.example')['nodeId']
backend_id = browser.execute_cdp('DOM.describeNode', nodeId: node_id)['node']['backendNodeId']
ax = browser.execute_cdp('Accessibility.getPartialAXTree', backendNodeId: backend_id,
                                                           fetchRelatives: false)['nodes'].first
ax['ignored']            # => true
ax['role']['value']      # => "none"
ax['ignoredReasons']     # => [{ "name" => "uninteresting", ... }]
```

For example, Chrome ignores a plain inline `<i>`, but exposes `<i id="…">` as
a separate `generic` object, which changes how Orca reads the line.

## Probes

Before writing assertions, it often helps to write a probe: an unasserted
`:screen_reader` example that `puts` what each helper returns at each step.
Don't commit probes. Delete them once the real spec exists.
