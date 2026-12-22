# Better keeper recommendation for similar photos

## Status: implemented 2026-12-22

Changes from the plan, based on checks against the real library:
- Undated and placeholder dates lose to any believable date (user request).
- Confirmed: Photos keeps the original EXIF date when a date is adjusted.
- Embeddings alone cannot tell a re-shared copy from a new shot. Added a pixel match (0.995).
- Shots within 60 seconds are one burst and keep only the best.
- When the best image lacks the best date, both are kept.
- Not done: tuning the best-shot rules against labeled groups.

## Problem

`QualityScorer` computes: pixels/50MP x 0.5 + bit depth x 0.2 + RAW x 0.2 + bytes/100MB x 0.1.
Date is used only when two scores are exactly equal. Image content is never scored.

## Evidence (read-only replay of index.db, 43,145 embeddings, threshold 0.95)

- 360 similar groups. In 355, all photos have the same pixel count, so file size decides.
- 30 groups span more than 1 year. In 10, the pick is not the oldest photo.
- Example: 1981-07-26, 3,449,074 bytes, loses to 2020-05-26, 3,451,636 bytes. Same pixels.
- 233 groups contain a photo the user deleted and one the user kept:

| Rule | Pick was kept |
|---|---|
| Current | 222 / 233 |
| Same resolution (within 10%), then oldest date | 226 / 233 |

The new rule fixed all 4 date overrides and broke none. Seven misses remain: 3 have
identical date, pixels and bytes; 3 have the same date and pixels but the user kept the
smaller file; 1 kept a newer, smaller image.

Limit: the app preselects its pick, so these decisions favor the current rule.

## Design: ordered rules, not one weighted sum

First split a group into copies (same image) and different shots.

Among copies, stop at the first rule that decides:
1. Resolution: drop photos below 90% of the largest pixel count.
2. Date:
   a. Prefer a photo whose Photos date differs from its embedded EXIF date by more
      than 1 day. That is a corrected date.
   b. If no photo has that evidence, and dates differ by more than 1 day, prefer the oldest.
3. User signals: favorite, then edited (`hasAdjustments`).
4. Format: RAW, then Live Photo, then original format over a re-encode.
5. File size, only if it differs by more than 10%.
6. Stable tie-break: oldest date, then id.

If rule 1 drops a photo with a corrected date, flag the conflict. Do not hide it.

Among different shots, rank by faces (eyes open, capture quality), sharpness and
Vision aesthetics score. Recommend more than one keeper when shots differ enough.
Do not apply rule 2b here: photos from different years can look alike.

## Phases

### 1. Date rule and honest reasons
- Replace the comparison in both `selectKeeper` functions with rules 1, 2b, 5 and 6.
- Read `creationDate` from the live PHAsset, not only from the index.
- Fix the inspector: it says "Original photo (older creation date)" even when the
  recommended photo is the newer one (`DuplicateBrowserView`, quality factors).
- Show the rule that decided.
- Tests: the 4 date overrides as fixtures, plus the cases in `QualityScorerTests`.

### 2. Detect corrected dates
- CLI first: print Photos date, EXIF date and file name for each photo in similar groups.
- Unproven assumption to check: Photos keeps the original EXIF when the user adjusts a date.
- Read only the start of the original file, only for group members, with no network access.
- Add rule 2a. Handle time zones, missing EXIF and iCloud-only originals.

### 3. Best shot and multiple keepers
- Add the content ranking and the copy / different-shot split.
- `group_members.isKeeper` already allows many keepers. `updateGroupKeeper`,
  `keepRecommendation` and `keeperId` readers assume one and must change.
- Needs ground truth: the user labels about 50 groups at thresholds 0.80 to 0.90.

## Related defect (separate fix)

`computeHashesWithCheckpoint` does not re-hash a modified photo that has a cached hash,
so an edited photo keeps its old hash.
