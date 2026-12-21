# Later

## Spices used in different forms (leaf vs seed)

Split into one name per plant part, e.g. `coriander-seed` / `coriander-leaf`, only where
the parts are used differently: coriander, fenugreek, fennel (seed/fronds), dill (seed/weed),
mustard (seed/greens), celery (seed/leaf). Single-form spices (cumin, etc.) keep one name.

- In `data/blends.tsv`, rename to the exact part: `coriander` → `coriander-seed` (garam masala,
  baharat, ras el hanout, berbere, both curry powders), `fenugreek` → `fenugreek-seed`,
  `fennel` → `fennel-seed`, `mustard` → `mustard-seed`.
- `data/coriander.tsv` mixes both forms: delete it, then
  `./research.sh coriander-seed` and `./research.sh coriander-leaf`.
- Maybe later: a combined "coriander" view via rows like `coriander-seed  coriander` in
  blends.tsv; needs the roll-up to follow chains so blend dishes reach it too.

## Similarly named but different spices

Give each its own unambiguous name: `fenugreek` / `blue-fenugreek`,
`green-cardamom` / `black-cardamom` / `korarima`.

- In `data/blends.tsv`, rename `cardamom` → `green-cardamom` (advieh, baharat, garam masala,
  Japanese curry powder). Berbere's cardamom would be `korarima` if added.
- Add to the research.sh prompt: "Count only $name itself, not related or similarly named
  plants (e.g. black cardamom or korarima when researching green cardamom)."
- Only if results still come back muddled: let research.sh take an optional botanical name
  (e.g. Trigonella caerulea for blue fenugreek) to pin it down.
