Perfect. This is the right thing to design next because trust mode is not a feature — it’s an earned state. If you get this journey right, users will want to skip reviews later.

Below is a clear, Figma-ready onboarding → trust mode journey, designed explicitly for:
	•	macOS expectations
	•	Power users
	•	Repeat usage
	•	Eventual “set it and forget it” behavior

I’ll structure this as 6 stages, each with:
	•	User mindset
	•	Screen purpose
	•	Layout spec (Figma-ready)
	•	What trust is earned at that stage

⸻

🧭 Trust Journey Overview

Stage	User State	Goal
0	Curious	“Is this safe?”
1	Cautious	“Show me what you see”
2	Verifying	“Do I agree with you?”
3	Confident	“You’re usually right”
4	Delegating	“Handle the obvious stuff”
5	Autonomous	“Just keep things clean”


⸻

0️⃣ First Launch — Safety First

User mindset

“You’re touching my photo library. Don’t screw this up.”

Screen: Welcome + Guardrails

Figma frame: 900 × 600

┌────────────────────────────────────────┐
│ Photo Dedup                            │
│                                        │
│ Clean up duplicate photos — safely     │
│                                        │
│ ✔ Never deletes originals              │
│ ✔ Supports undo                        │
│ ✔ You stay in control                  │
│                                        │
│ What would you like to find?           │
│ [✓] Exact duplicates (easy wins)       │
│ [✓] Similar photos (review needed)     │
│                                        │
│ [ Continue ]                           │
└────────────────────────────────────────┘

Trust earned
	•	Explicit reassurance
	•	No “delete” language
	•	User opts into similarity detection

⸻

1️⃣ First Scan — Transparency Over Speed

User mindset

“What are you doing right now?”

Screen: Scan Progress with Meaning

Figma frame: 1000 × 600

┌────────────────────────────────────────┐
│ Scanning your library                  │
│                                        │
│ Preparing photos                       │
│ ▓▓▓▓▓▓▓▓░░░░░░░░░                      │
│                                        │
│ Analyzing visual similarity            │
│ ▓▓▓▓░░░░░░░░░░░░░                      │
│                                        │
│ Grouping duplicates                    │
│ ░░░░░░░░░░░░░░░░░                      │
│                                        │
│ This may take a few minutes            │
└────────────────────────────────────────┘

Design notes
	•	Avoid “Embedding” or ML jargon
	•	Steps feel intentional, not magical
	•	No spinning wheel of death

Trust earned
	•	User understands how conclusions are formed

⸻

2️⃣ First Results — Let Me Browse

User mindset

“Show me what you found before you touch anything.”

Screen: Results Summary + Browse

Figma frame: 1200 × 700

┌────────────────────────────────────────┐
│ Scan Complete                          │
│                                        │
│ We found:                              │
│                                        │
│ Easy duplicates      245 photos        │
│ Similar photos       143 groups        │
│                                        │
│ [ Browse Easy ]   [ Browse Similar ]   │
│                                        │
│ Nothing is deleted yet                │
└────────────────────────────────────────┘

Critical choice

User is never forced into linear review.

Trust earned
	•	Immediate auditability
	•	Clear separation of risk levels

⸻

3️⃣ Review Mode — Agreement Building

User mindset

“Do you pick what I would pick?”

This is where your recommendations quietly shine.

Screen: Compare + Explanation

(You already designed this, but now with onboarding context)

Key onboarding addition:

ⓘ Why this one?
Sharper focus · Better exposure · Larger file

Soft microcopy (important)

“We’ll remember your preferences”

(You don’t even have to actually learn yet — the perception matters.)

Trust earned
	•	User agrees with multiple recommendations
	•	Confidence begins to compound

⸻

4️⃣ Trust Invitation — Ask, Don’t Push

This is the most important moment.

Trigger condition

After user:
	•	Reviews ~10–20 groups OR
	•	Accepts multiple recommendations without changes

Screen: Trust Mode Offer

Figma frame: 900 × 600

┌────────────────────────────────────────┐
│ You seem comfortable with these results│
│                                        │
│ Want to speed things up next time?     │
│                                        │
│ Trust Mode can automatically:          │
│ ✔ Remove exact duplicates              │
│ ✔ Apply the same choices you’ve made   │
│ ✔ Always keep the best photo           │
│                                        │
│ You can review or undo at any time     │
│                                        │
│ [ Enable Trust Mode ]   [ Not Now ]    │
└────────────────────────────────────────┘

Why this works
	•	Framed as help, not automation
	•	Opt-in, reversible
	•	Based on observed behavior

Trust earned
	•	User delegates responsibility willingly

⸻

5️⃣ Trust Mode Summary — Explicit Rules

User mindset

“Tell me exactly what you will do.”

Screen: Trust Rules Dashboard

Figma frame: 1100 × 700

┌────────────────────────────────────────┐
│ Trust Mode                             │
│                                        │
│ Automatic actions                      │
│ ✔ Exact duplicates                     │
│ ✔ Similar photos above 95% similarity  │
│                                        │
│ Always keep                            │
│ ✔ Highest resolution                   │
│ ✔ Oldest original                      │
│ ✔ Favorites & edited photos            │
│                                        │
│ Safety                                 │
│ ✔ Undo supported                       │
│ ✔ Review anytime                       │
│                                        │
│ [ Run Cleanup ]                        │
└────────────────────────────────────────┘

Trust earned
	•	Rules are visible and predictable
	•	No “black box” fear

⸻

6️⃣ Repeat Use — Zero Friction

Subsequent launches

User sees this instead of onboarding:

Last cleanup:
• 388 duplicates removed
• Jan 19, 2026

[ Run Again ]   [ Browse Results ]

At this point, Trust Mode feels earned, not risky.

⸻

Final Principle (This Is Key)

Trust mode is not a toggle.
It’s a relationship milestone.

You’ve designed:
	•	Auditability before automation
	•	Choice before control
	•	Confidence before speed

