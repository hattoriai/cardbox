# Changelog

All notable changes to Cardbox are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and Cardbox follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.5.0] - 2026-12-10

Importing a CSV file, the table's editors of several values, a picker of
related records, and a gallery view. An app's `allow?/3` is asked
`:link_to` (see Changed).

### Added

- `Cardbox.Import`: records from a CSV file (or tab- or
  semicolon-separated), as a spreadsheet or Notion exports it. Its
  columns are matched to fields by name, or added as fields of the type
  their values have (numbers, money, percentages, dates, checkboxes,
  links, emails, selects, multi-selects). Values are taken as people
  write them (`1,200.50`, `$12.50`, `50%`, `December 31, 2026`, `Yes`,
  `UI, Docs`), a select's new names are added to its choices, relations
  link records by their titles, and people are found by name or email. A
  value its field does not take is left empty and said (of ten
  values or more, nine in ten of a type make the column that type), and
  the records are added, all or none, as one event, `:records_imported`,
  with them all (`Cardbox.Masu.relay/2` passes it on). Your module's
  `import_table/4` runs it.
- `Cardbox.Masu.table/1` edits the cells of several values: a
  multi-select's choices and several people with a list to tick, and a
  relation with a search of the related records. A multi-select takes
  its choices' names apart by commas too (`"UI, Docs"`), so a paste
  into its cell works, as do several people's names.
- `Cardbox.RelationPicker`: the records a relation links to, in a form,
  with a search of the related collection for others, for a form of your
  own (a record's page). A record linked fires the form's change event,
  as a box ticked does.
- A `gallery` view type: `cover` (a file field's first image, or a URL
  field), `card_fields`, `size`, `fit` and `shape` (a wide, square or tall
  cover, as a book's). `Cardbox.Card` gives a card's
  `title/2`, `cover/3` and `values/4`, with the titles of the records
  relations link to (`titles/3`) and numbers in their unit (`50%`,
  `1,200 JPY`).

### Changed

- A board's cards (`Cardbox.Narabe`) show numbers in their unit and with
  their thousands apart, as `Cardbox.Card` does.
- `gallery` is a view type of Cardbox's: an app with a view type of that
  name of its own gives it another name.
- `allow?/3` is asked `:link_to` of a collection a relation links to:
  before a relation to it is added, before `Cardbox.RelationPicker`
  searches it (it takes the `actor`; `Cardbox.Masu.table/1` gives its
  own), and before an import finds its records by title. True by
  default: answer whether the actor may read it.

### Fixed

- A person field changed to take several people keeps each record's
  person, as a list of one; changed back, it keeps the first of them.
  Their values stayed as they were, which the field's filters misread.
- A two-way relation asks `allow?/3` for `:change_fields` on its other
  collection too, which gains a field: an actor who may change one
  collection's fields no longer adds a field to one they may not.

## [0.4.0] - 2026-12-10

A table that saves its view's layout, pins columns, and shows money and
percentages. Needs Masu 0.10.1.

### Added

- `Cardbox.Masu.table/1` takes `save_layout`: a column the person moves,
  hides, pins or resizes is saved into the view's options, as the actor,
  for everyone who opens the view. `Cardbox.Masu.layout_options/2` gives
  a view's options with a grid's layout, for an app that saves it its own
  way with Masu's `on_layout`, which the table now passes on, as it does
  `select`, `resizable` and `movable`.
- A table view's `pinned` option: its columns pinned to the start or the
  end, by field key (`%{"title" => "start"}`).
- A currency number shows as money in its currency in a Masu grid, and a
  percent number as the percentage it holds (`50` as `50%`).

### Changed

- Cardbox's Masu grids need Masu 0.10.1 (`~> 0.10.1`).
- A view's grid reads its rows again when the view's query changes, not
  when its options do (a column moved or resized): its source holds the
  query only.

### Fixed

- A chart of a percent number writes it as the percentage it holds: an
  average of `50` is `50%`, not `5000%`.

## [0.3.1] - 2026-12-10

A table with no filters of its own, for an app that keeps a view's
filters in its saved query.

### Added

- `Cardbox.Masu.table/1` takes `filterable={false}`, for a grid with no
  filters of its own when the app's filters are the saved view's, and
  Masu's `multi_sort`.

### Fixed

- The docs of `Cardbox.Masu.table/1`: a row action is given the grid's
  row, a map with the record's id under `"id"`, not the id; the example
  "Open" reads `&1["id"]`.

## [0.3.0] - 2026-12-10

Masu's actions in the table, a board card's values for a card of your
own, and dependencies with no known security advisories.

### Added

- `Cardbox.Masu.table/1` takes Masu's actions (`Masu.Action`) and gives
  them to the grid: `:row_action` (an "Open" that opens a record on a page
  of its own), `:header_action`, `:cell_action` and `:action`, with
  `on_row_activate`, `on_select`, `selectable` and `cell_menu`.
- `Cardbox.Narabe.card_values/4`: a card's values as the board's own card
  shows them, for a `:card` slot of your own.

### Changed

- Cardbox requires Ecto 3.14.3 or later (it was 3.13): earlier versions
  have EEF-CVE-2026-118391, an unbounded query cache. Ecto SQL is now
  `~> 3.14`.

### Security

- The lock file takes the fixed versions of the dependencies with security
  advisories: Ecto 3.15.0, DBConnection 2.10.3, Phoenix 1.8.17,
  Phoenix.HTML 4.4.0, Phoenix LiveView 1.2.16 and Plug 1.20.4. Phoenix,
  Phoenix.HTML, Phoenix LiveView and Plug come from the views' libraries:
  update them in your app's lock file too.

## [0.2.0] - 2026-10-26

Field types of your app's own, a file field, and records that follow an
update.

### Added

- Field types of your app's own (`Cardbox.FieldType`, `config :cardbox,
  types: [...]`): a name and a cast, and if it likes a kind (how it
  filters and sorts), options checked with the collection, words for a
  table and a board, a JSON Schema and search words. A type named as one
  of Cardbox's is refused.
- `c:Cardbox.after_update/4`: after an update that changed a record, in
  its transaction, the records to insert with it, or an error that undoes
  the update. They are inserted by the update's actor and broadcast as
  `:record_inserted`.
- A `file` field: files your app stored (Storehouse's, say), each kept as
  where it is and what it is (`key`, `url`, `name`, `content_type`,
  `bytes`, `preview`), at most 20 to a value. Its `url` and `preview` are a
  path of your app or an `https://` address, its name loses control and
  direction characters. It filters by being empty or not, its files'
  names are in the search text, `Cardbox.Record.to_map/2` gives each file
  whole, a table shows each as a link (`a.cardbox-file`), and a board
  card by name.

### Fixed

- `Cardbox.Masu`: a grid's `"me"` is its actor by `c:Cardbox.actor_id/1`,
  as everywhere else. An actor such as a scope struct no longer crashes
  the grid when its view filters on `"me"`.

## [0.1.0] - 2026-10-25

### Added

- Collections (`use Cardbox`): records of one kind in your database, on
  PostgreSQL or SQLite, with an owner of your app's (`{type, id}`).
- Versioned tables (`Cardbox.Migrations`): your migration pins a version
  (`up(version: 1)`, `down(to: 0)`), the version a database is at is kept
  in `cardbox_schema`, and `mix cardbox.gen.migration` writes the
  migration from the version your migrations pin to the latest.
  `check/1` says whether a database is at the latest.
- `mix cardbox.install`: your module of Cardbox's and the migration, with
  Igniter (`mix igniter.install cardbox`) or without.
- Fields of fourteen types: text, number (and its format), checkbox, date
  (and a time), select, multi-select, status (choices in groups), person,
  URL, email, phone, relation, and who made and changed each record and
  when. Keys made once from names, so a rename changes no data; choices
  kept by id, in Erabi's nine colours; a change of type converts the
  values; a choice removed leaves the records that had it.
- Relations as rows of `cardbox_links`, kept whole by the database, with
  two-way relations whose other side reads the same links.
- One write path: values checked against their fields, every error at
  once with what the field takes, `allow?/3`, a compare-and-swap of the
  values a writer saw (`expect:`), the collection's order (Narabe's
  positions), who changed what, and an event to the collection's topic
  (`Cardbox.Event`) and to telemetry.
- Queries: conditions in groups of `and` and `or`, days said in words read
  when the query runs, "me", status groups, sorts with empty values last,
  and a search without case or accents in a search text column, on every
  database; the same answers in Elixir (`meets?/4`).
- Saved views of six types (table, board, list, calendar, chart, canvas),
  shared or someone's own, kept in step when a field is deleted.
- `Cardbox.Masu`: a collection as a Masu grid, sorted, filtered and
  searched in the database, edited through Cardbox, with chips for
  choices, people by name and relations by title.
- `Cardbox.Narabe`: a collection as a Narabe board, a column for each
  choice, person or tick of the view's field; a card moved to another
  column takes its value, and its place.
- `Cardbox.Hakushi`: a collection as a Hakushi canvas, its edges a
  relation's links, its places kept in the view.
- `Cardbox.Koyomi`: a collection as a Koyomi calendar, each record on the
  day of the view's date field, toned by its status's group, the days read
  a month or a few at a time.
- `Cardbox.Fude`: a collection as a Fude chart (bar, line, area, pie,
  donut, a number), grouped and aggregated in the database through the
  view's query, choices in their order and colours.
- `group/3`: records grouped by fields (dates by day, month or year) and
  counted or aggregated in the database, on PostgreSQL and SQLite.
- Views of an app's own types (`use Cardbox, views: [...]`), their options
  checked by `c:Cardbox.check_view/3`.
- `Cardbox.describe/1`: a collection as an agent reads it, and
  `Cardbox.json_schema/1`: the values of its records as a JSON Schema.
- The development app (`mix dev`).
