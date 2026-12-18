# Round 8, settings: Why is this off?, Settings with a past

Walk on a real machine running the image with round 8, as a person would. The spec is
`amethystora-plans/ui-ideas/r8-r9/spec-settings.md`. Mark each line as the other files do: `→ PASS`, `→ FAIL: what was seen`.

## R8-16 Why is this off?

- [ ] R8-SETTINGS-01 A reason and its step. How: turn **Phone pairing** off in Control › Desktop, then look at **Ring the phone**. Expect: it is greyed, "Turn Phone pairing on first." under it, and **Go to Phone pairing** beside it; pressing that scrolls to the Phone pairing card on the same page. With pairing on, neither line shows.
- [ ] R8-SETTINGS-02 Across pages. How: turn the AI agent off (Control › AI agent), go to any other page and search for "Ask about a selection", or open `amethystora-control agent agent-selection`. Expect: "The agentic features are off." and **Go to Agentic features**, which shows the AI agent page at that card.
- [ ] R8-SETTINGS-03 Security only opens. How: with Security's "Let another computer see or extend this screen" off, look at Control › Desktop › Sharing. Expect: both switches greyed with the reason, and **Open Security** opens Security on its Network page; nothing in Security changed by itself, and Control has no switch for it.
- [ ] R8-SETTINGS-04 No step where none exists. How: on a machine without a sealed image or a light sensor, find a greyed entry whose reason is the hardware or the image (for example the boot menu's artwork on a sealed machine, or the battery limit on a desktop). Expect: the reason alone, no button.
