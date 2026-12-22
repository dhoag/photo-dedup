# Estimate Date

An "Estimate Date" button under each recommended photo in the review inspector. It lists up
to 3 likely periods from visually similar photos, each with its best-match thumbnail.
Design reviewed by Fable. "Use This Date" (user request) sets the date in Photos to the best
match's date and time, after a confirmation. It applies to the whole group by default (user
request), or only to the recommended photo. Nothing else is written.

## Changes from the request
- **No 75% limit.** The photo that prompted this has no match above 55% outside its group.
  Use the 20 most similar photos and label how strong the best match is.
- **A period, not one day.** Similar photos point to an era, seldom to the exact day.
- **No age signal.** Apple's public APIs give no age or identity.

## Algorithm (`DateEstimator`)
1. Compare the photo's stored embedding with every indexed photo.
2. Ignore the whole group, photos dated within 24 h of any group photo (the same wrong
   import date), and default dates (1904, 1970, 1980, 2000, 2001 January 1).
3. Take the 20 most similar. Split them by date where the gap exceeds 30 days.
4. Score each period: sum of similarity cubed, divided by the square root of the number of
   library photos in that year. Copies within 5 s count once.
5. Return the best 3.

Labels by best match: 60% or more "Good match", 45% or more "Possible", else "Weak guess".

## Fable's measurement (2,000 photos, whole day hidden)
Any of 3 periods within 1 year: 68%. Chance: 43%.

## Check
`photo-dedup estimate-date --validate 500` must reach 65% on the same measure.

## Status: implemented 2026-12-22
Swift result on 2,000 random photos (two runs): any period within 1 year 64-65%, first period
31-32%. This is at the 65% target, slightly below Fable's 68%. The division by year size costs
about 2 points overall but helps photos from before 2010 (Fable: 70% to 82%).
The button is in the metadata panel under the recommended photo, in both canvases (not the inspector).

Added on user request: when the group's dates differ by more than a day, its most believable date
(the keeper's date rules) is the first choice, followed by at most 2 estimates.
