defmodule Cardbox.Import do
  @moduledoc """
  Records from a CSV file, as a spreadsheet or Notion exports it: its
  columns matched to the collection's fields by name, or added as new
  fields of the type their values have, and its values taken as people
  write them (`Yes`, `1,200`, `$12.50`, `50%`, `December 31, 2026`,
  `UI, Docs`).

      {:ok, table} = Cardbox.Import.read(csv)
      columns = Cardbox.Import.columns(collection, table)
      {:ok, result} = MyApp.Cardbox.import_table(collection, table, columns, actor: user)

  `read/2` reads the file into a `Cardbox.Import` table: its headers and
  its rows. `columns/3` says what each column becomes, for the app to
  show and the person to change: an existing field (`"field"`, its key),
  a new field (`"field" => nil`, with a `"type"` and its `"options"`), or
  nothing (`"skip" => true`). The import (`import_table/4` of your Cardbox
  module, run as the actor) adds the new fields, the choices a select or
  a multi-select does not have yet, and the records, all of them or none.

  A value that is not one of its field (a text in a number column) is
  left empty, and the result says which (`skipped`), rather than the
  import refused. A column of ten values or more is of a type when nine
  in ten of its values are: a stray `N/A` does not make it text. The records added are one event, `:records_imported`,
  with them all.

  ## Values

  | Field | Takes |
  | --- | --- |
  | number | `1200`, `1,200.50`, `1.200,50`, `$12.50`, `€12`, `12 EUR`, `(12)` as -12; a percent number `50%` as 50 |
  | checkbox | `Yes`/`No`, `true`/`false`, `x`, `✓`, `checked`, `1`/`0` |
  | date | `2026-12-31`, `2026/12/31`, `December 31, 2026`, `31 Dec 2026`, `12/31/2026` (`date_order`), with a time (`3:00 PM`, `15:00`); the start of a Notion range (`… → …`) |
  | select, status | a choice by its name; a name it does not have is added (not to a status) |
  | multi-select | names apart by commas |
  | person | a person of `people` by name or email |
  | relation | records of the related collection by their title, apart by commas (Notion's `Title (https://…)` too) |
  | file | not imported |

  Options of `read/2`, `columns/3` and the import: `max_rows` (10,000),
  `date_order` (`:mdy`, the default, or `:dmy`, for `03/04/2026`; a day
  over 12 says which), `people` (`%{id, name}`, and an `email`).
  """

  alias Cardbox.{Choice, Collection, Collections, Error, Field, Records, Store, Type}

  defstruct headers: [], rows: []

  @type t :: %__MODULE__{headers: [String.t()], rows: [[String.t()]]}

  @type column :: %{
          required(String.t()) => term()
        }

  @max_rows 10_000
  @max_columns 100
  @max_choices 50
  @max_choice 40
  @currencies %{
    "$" => "USD",
    "€" => "EUR",
    "£" => "GBP",
    "¥" => "JPY",
    "₩" => "KRW",
    "₹" => "INR"
  }
  @months ~w(january february march april may june july august september october november december)
  @yes ~w(yes true checked x ✓ ✔ y on)
  @no ~w(no false unchecked n off)

  ## Reading

  @doc """
  A CSV (or a tab- or semicolon-separated file) as a table: its first row
  the headers, the others its rows, each as long as the headers.
  """
  @spec read(binary(), keyword()) :: {:ok, t()} | {:error, String.t()}
  def read(text, opts \\ []) when is_binary(text) do
    max_rows = Keyword.get(opts, :max_rows, @max_rows)
    text = String.replace_prefix(text, "﻿", "")

    cond do
      not String.valid?(text) ->
        {:error, "the file is not UTF-8 text"}

      String.trim(text) == "" ->
        {:error, "the file is empty"}

      true ->
        [headers | rows] = text |> parse(separator(text)) |> Enum.reject(&blank_row?/1)
        headers = headers(headers)

        cond do
          length(headers) > @max_columns ->
            {:error, "a file has at most #{@max_columns} columns"}

          length(rows) > max_rows ->
            {:error, "a file has at most #{max_rows} rows, got: #{length(rows)}"}

          true ->
            width = length(headers)
            rows = Enum.map(rows, &(&1 |> Enum.take(width) |> pad(width)))
            {:ok, %__MODULE__{headers: headers, rows: rows}}
        end
    end
  end

  # The separator of the first line: a tab, a semicolon or a comma.
  defp separator(text) do
    line = text |> String.split(["\r\n", "\n"], parts: 2) |> hd()
    counts = for s <- [",", "\t", ";"], do: {s, length(String.split(line, s)) - 1}
    {s, n} = Enum.max_by(counts, &elem(&1, 1))
    if n == 0, do: ",", else: s
  end

  # RFC 4180: fields apart by the separator, rows by a line break, a field
  # in double quotes may hold both, and "" is a quote.
  defp parse(text, sep), do: parse(text, sep, [], [], "", false)

  defp parse("", _sep, rows, row, field, _quoted),
    do: Enum.reverse([Enum.reverse([field | row]) | rows])

  defp parse(<<?", ?", rest::binary>>, sep, rows, row, field, true),
    do: parse(rest, sep, rows, row, field <> "\"", true)

  defp parse(<<?", rest::binary>>, sep, rows, row, field, true),
    do: parse(rest, sep, rows, row, field, false)

  defp parse(<<?", rest::binary>>, sep, rows, row, "", false),
    do: parse(rest, sep, rows, row, "", true)

  defp parse(<<c::utf8, rest::binary>>, sep, rows, row, field, true),
    do: parse(rest, sep, rows, row, field <> <<c::utf8>>, true)

  defp parse(<<"\r\n", rest::binary>>, sep, rows, row, field, false),
    do: parse(rest, sep, [Enum.reverse([field | row]) | rows], [], "", false)

  defp parse(<<"\n", rest::binary>>, sep, rows, row, field, false),
    do: parse(rest, sep, [Enum.reverse([field | row]) | rows], [], "", false)

  defp parse(<<c::utf8, rest::binary>>, sep, rows, row, field, false) do
    if <<c::utf8>> == sep,
      do: parse(rest, sep, rows, [field | row], "", false),
      else: parse(rest, sep, rows, row, field <> <<c::utf8>>, false)
  end

  defp blank_row?(row), do: Enum.all?(row, &(String.trim(&1) == ""))

  # Headers trimmed, an empty one named by its place, and none twice.
  defp headers(headers) do
    headers
    |> Enum.with_index(1)
    |> Enum.map(fn {h, i} -> if String.trim(h) == "", do: "Column #{i}", else: String.trim(h) end)
    |> Enum.map_reduce(%{}, fn h, seen ->
      n = Map.get(seen, String.downcase(h), 0)
      {if(n == 0, do: h, else: "#{h} #{n + 1}"), Map.put(seen, String.downcase(h), n + 1)}
    end)
    |> elem(0)
  end

  defp pad(row, width) when length(row) >= width, do: row
  defp pad(row, width), do: row ++ List.duplicate("", width - length(row))

  ## Columns

  @doc """
  What each column of the table becomes: the collection's field of its
  name (`"field"`, its key), or a new field (`"field" => nil`) of the
  type its values have (`"type"`, `"options"`). Each has its `"name"` and
  its `"index"`; `"skip" => true` leaves it out.
  """
  @spec columns(Collection.t(), t(), keyword()) :: [column()]
  def columns(%Collection{} = collection, %__MODULE__{headers: headers} = table, opts \\ []) do
    for {name, i} <- Enum.with_index(headers) do
      case match(collection, name) do
        %Field{} = field ->
          %{"name" => name, "index" => i, "field" => field.key, "skip" => false}

        nil ->
          {type, options} = infer(values(table, i), opts)

          %{
            "name" => name,
            "index" => i,
            "field" => nil,
            "type" => type,
            "options" => options,
            "skip" => false
          }
      end
    end
  end

  defp match(collection, name) do
    down = String.downcase(name)

    Enum.find(collection.fields, fn f ->
      String.downcase(f.name) == down or f.key == down
    end)
  end

  defp values(%__MODULE__{rows: rows}, i),
    do: for(row <- rows, v = String.trim(Enum.at(row, i, "")), v != "", do: v)

  @doc false
  # The type of a column's values, and its options.
  @spec infer([String.t()], keyword()) :: {String.t(), map()}
  def infer([], _opts), do: {"text", %{}}

  def infer(values, opts) do
    Enum.find_value(
      [&checkbox_type/2, &number_type/2, &date_type/2, &text_type/2, &choice_type/2],
      {"text", %{}},
      & &1.(values, opts)
    )
  end

  defp checkbox_type(values, _opts) do
    if mostly?(values, &(String.downcase(&1) in (@yes ++ @no) and &1 not in ["y", "n"])),
      do: {"checkbox", %{}}
  end

  defp number_type(values, _opts) do
    case all_ok(values, &number/1) do
      nil -> nil
      numbers -> {"number", number_format(numbers)}
    end
  end

  defp date_type(values, opts) do
    case all_ok(values, &moment(&1, opts)) do
      nil ->
        nil

      dates ->
        time? = Enum.any?(dates, &match?({:datetime, _}, &1))
        {"date", if(time?, do: %{"time" => true}, else: %{})}
    end
  end

  defp text_type(values, _opts) do
    cond do
      mostly?(values, &url?/1) -> {"url", %{}}
      mostly?(values, &(&1 =~ ~r/^[^\s@]+@[^\s@]+\.[^\s@]+$/)) -> {"email", %{}}
      true -> nil
    end
  end

  defp choice_type(values, _opts) do
    cond do
      names = multi(values) -> {"multi_select", %{"choices" => names}}
      names = select(values) -> {"select", %{"choices" => names}}
      true -> nil
    end
  end

  # The values a type reads, if it reads enough of them: all of a few, or
  # nine in ten of ten or more (a stray "N/A" is left empty and said).
  defp all_ok(values, fun) do
    read = for v <- values, {:ok, x} <- [fun.(v)], do: x
    if enough?(length(read), length(values)), do: read
  end

  defp mostly?(values, fun), do: enough?(Enum.count(values, fun), length(values))

  defp enough?(fit, count) when count < 10, do: fit == count
  defp enough?(fit, count), do: fit * 10 >= count * 9

  # Money if every value has the same currency, a percentage if every
  # value has %.
  defp number_format(numbers) do
    case numbers |> Enum.map(&elem(&1, 1)) |> Enum.uniq() do
      [:percent] -> %{"format" => "percent"}
      [{:currency, code}] -> %{"format" => "currency", "currency" => code}
      _ -> %{}
    end
  end

  defp url?(v) do
    uri = URI.parse(v)
    uri.scheme in ~w(http https) and is_binary(uri.host) and uri.host != ""
  end

  # A column of names apart by commas, some of them more than once.
  defp multi(values) do
    if Enum.any?(values, &String.contains?(&1, ",")) do
      items = Enum.flat_map(values, &split/1)
      distinct = Enum.uniq(items)

      if length(distinct) <= @max_choices and length(distinct) < length(items) and
           Enum.all?(distinct, &(String.length(&1) <= @max_choice)),
         do: distinct
    end
  end

  # A column of a few names, each more than once.
  defp select(values) do
    distinct = Enum.uniq(values)

    if length(distinct) <= @max_choices and length(distinct) * 2 <= length(values) and
         Enum.all?(distinct, &(String.length(&1) <= @max_choice)),
       do: distinct
  end

  defp split(text),
    do: text |> String.split(",") |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == ""))

  ## Values

  @doc false
  # A number as people write it: {:ok, {number, :plain | :percent |
  # {:currency, code}}}.
  @spec number(String.t()) :: {:ok, {number(), term()}} | :error
  def number(text) do
    text = text |> String.trim() |> String.replace([" ", " ", " ", "'"], "")
    {text, negative?} = parens(text)
    {text, kind} = unit(text)

    with {:ok, n} <- plain_number(text) do
      {:ok, {if(negative?, do: -n, else: n), kind}}
    end
  end

  defp parens("(" <> rest) do
    if String.ends_with?(rest, ")"),
      do: {String.trim_trailing(rest, ")"), true},
      else: {rest, false}
  end

  defp parens(text), do: {text, false}

  defp unit(text) do
    cond do
      String.ends_with?(text, "%") ->
        {String.trim_trailing(text, "%"), :percent}

      sym =
          Enum.find(
            Map.keys(@currencies),
            &(String.starts_with?(text, &1) or String.ends_with?(text, &1))
          ) ->
        {text |> String.replace(sym, ""), {:currency, @currencies[sym]}}

      m = Regex.run(~r/^([A-Z]{3})(-?[\d.,]+)$|^(-?[\d.,]+)([A-Z]{3})$/, text) ->
        case m do
          [_, code, n] -> {n, {:currency, code}}
          [_, "", "", n, code] -> {n, {:currency, code}}
        end

      true ->
        {text, :plain}
    end
  end

  defp plain_number(text) do
    text = separators(text)

    cond do
      text =~ ~r/^[+-]?\d+$/ -> {:ok, String.to_integer(text)}
      text =~ ~r/^[+-]?(\d+\.\d*|\.\d+)$/ -> {:ok, text |> pad_point() |> String.to_float()}
      true -> :error
    end
  end

  # 1,234.56 and 1.234,56: the last of them is the point; 1,234,567 is
  # apart by thousands, and 12,5 has a point.
  defp separators(text) do
    cond do
      String.contains?(text, ",") and String.contains?(text, ".") ->
        {point, thousands} = if last_comma?(text), do: {",", "."}, else: {".", ","}
        text |> String.replace(thousands, "") |> String.replace(point, ".")

      text =~ ~r/^-?\d{1,3}(,\d{3})+$/ ->
        String.replace(text, ",", "")

      true ->
        String.replace(text, ",", ".")
    end
  end

  defp last_comma?(text) do
    reversed = String.reverse(text)
    :binary.match(reversed, ",") < :binary.match(reversed, ".")
  end

  defp pad_point(text) do
    text = if String.ends_with?(text, "."), do: text <> "0", else: text
    String.replace(text, ~r/^([+-]?)\./, "\\g{1}0.")
  end

  @doc false
  # A day or a moment as people write it: {:ok, {:date, Date} |
  # {:datetime, NaiveDateTime}}.
  @spec moment(String.t(), keyword()) :: {:ok, tuple()} | :error
  def moment(text, opts \\ []) do
    # The start of a Notion range.
    text = text |> String.split("→") |> hd() |> String.trim()
    {day, time} = time(text)

    with {:ok, date} <- day(day, Keyword.get(opts, :date_order, :mdy)) do
      case time do
        nil -> {:ok, {:date, date}}
        :error -> :error
        t -> {:ok, {:datetime, NaiveDateTime.new!(date, t)}}
      end
    end
  end

  # A time at the end: 15:00, 3:00 PM, 3 pm; or an ISO 8601 moment.
  @time ~r/^(.*?)[ T,]+(\d{1,2})(?::(\d{2}))?(?::(\d{2}))?\s*([AaPp][Mm])?(Z|[+-]\d{2}:?\d{2})?$/

  defp time(text) do
    case Regex.run(@time, text) do
      [_, day, h | rest] when day != "" ->
        [m, s, ampm, _zone] = rest ++ List.duplicate("", 4 - length(rest))
        if m == "" and ampm == "", do: {text, nil}, else: {day, clock_time(h, m, s, ampm)}

      _ ->
        {text, nil}
    end
  end

  defp clock_time(h, m, s, ampm) do
    h = h |> String.to_integer() |> clock(String.downcase(ampm))

    case Time.new(h, int_or_zero(m), int_or_zero(s)) do
      {:ok, t} -> t
      _ -> :error
    end
  end

  defp int_or_zero(""), do: 0
  defp int_or_zero(n), do: String.to_integer(n)

  defp clock(12, "am"), do: 0
  defp clock(h, "pm") when h < 12, do: h + 12
  defp clock(h, _), do: h

  @ymd ~r/^(\d{4})[-\/.](\d{1,2})[-\/.](\d{1,2})$/
  @numeric ~r/^(\d{1,2})[\/.-](\d{1,2})[\/.-](\d{4})$/
  @month_day ~r/^(?:[A-Za-z]+,?\s+)?([A-Za-z]+)\.?\s+(\d{1,2})(?:st|nd|rd|th)?,?\s+(\d{4})$/
  @day_month ~r/^(\d{1,2})(?:st|nd|rd|th)?\s+([A-Za-z]+)\.?,?\s+(\d{4})$/

  defp day(text, order) do
    text = String.trim(text)

    cond do
      m = Regex.run(@ymd, text) -> apply(&date/3, tl(m))
      m = Regex.run(@numeric, text) -> numeric(tl(m), order)
      m = Regex.run(@month_day, text) -> named(Enum.at(m, 1), Enum.at(m, 2), Enum.at(m, 3))
      m = Regex.run(@day_month, text) -> named(Enum.at(m, 2), Enum.at(m, 1), Enum.at(m, 3))
      true -> :error
    end
  end

  # 31/12/2026 and 12/31/2026: a day over 12 says which; else the order.
  defp numeric([a, b, y], order) do
    cond do
      String.to_integer(a) > 12 -> date(y, b, a)
      String.to_integer(b) > 12 or order != :dmy -> date(y, a, b)
      true -> date(y, b, a)
    end
  end

  defp named(month, d, y) do
    with {:ok, mo} <- month(month), do: date(y, mo, d)
  end

  defp month(name) do
    name = String.downcase(name)

    case Enum.find_index(
           @months,
           &(&1 == name or (String.length(name) >= 3 and String.starts_with?(&1, name)))
         ) do
      nil -> :error
      i -> {:ok, i + 1}
    end
  end

  defp date(y, m, d) do
    case Date.new(to_int(y), to_int(m), to_int(d)) do
      {:ok, date} -> {:ok, date}
      _ -> :error
    end
  end

  defp to_int(n) when is_integer(n), do: n
  defp to_int(n), do: String.to_integer(n)

  ## Importing

  @doc false
  # The import: new fields, new choices, then the records, as one event.
  @spec run(module(), Collection.t(), t(), [column()], keyword()) ::
          {:ok, %{collection: Collection.t(), records: list(), skipped: list()}}
          | {:error, Error.t()}
  def run(mod, %Collection{} = collection, %__MODULE__{} = table, columns, opts) do
    columns = Enum.reject(columns, &(&1["skip"] == true))

    with :ok <- Store.allow(mod, opts, :insert, collection),
         {:ok, collection, columns} <- add_fields(mod, collection, columns, opts),
         {:ok, collection} <- add_choices(mod, collection, table, columns, opts) do
      fields = Map.new(columns, &{&1["index"], Collection.field(collection, &1["field"])})
      titles = titles(mod, collection, table, columns, opts)

      {list, skipped} =
        table.rows
        |> Enum.with_index(1)
        |> Enum.map_reduce([], fn {row, n}, skipped ->
          Enum.reduce(columns, {%{}, skipped}, &cell(&1, &2, row, n, fields, titles, opts))
        end)

      with {:ok, records} <-
             Records.insert_all(
               mod,
               collection,
               list,
               Keyword.put(opts, :event, :records_imported)
             ) do
        {:ok, %{collection: collection, records: records, skipped: Enum.reverse(skipped)}}
      end
    end
  end

  # A cell's value into its record's values, or the reason it is not.
  defp cell(column, {values, skipped}, row, n, fields, titles, opts) do
    field = fields[column["index"]]
    text = row |> Enum.at(column["index"], "") |> String.trim()

    with {:ok, value} when not is_nil(value) <- value(field, text, titles, opts),
         {:ok, _} <- Type.cast(field, value, opts) do
      {Map.put(values, field.key, value), skipped}
    else
      {:ok, nil} -> {values, skipped}
      {:error, message} -> {values, [{n, column["name"], message} | skipped]}
    end
  end

  defp add_fields(mod, collection, columns, opts) do
    columns
    |> Enum.reduce_while({:ok, collection, []}, fn column, {:ok, collection, acc} ->
      case add_field(mod, collection, column, opts) do
        {:ok, collection, column} -> {:cont, {:ok, collection, [column | acc]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, collection, columns} -> {:ok, collection, Enum.reverse(columns)}
      error -> error
    end
  end

  defp add_field(mod, collection, %{"field" => nil} = column, opts) do
    attrs = %{
      name: column["name"],
      type: column["type"] || "text",
      options: column["options"] || %{}
    }

    with {:ok, collection} <- Collections.add_field(mod, collection, attrs, opts),
         do: {:ok, collection, Map.put(column, "field", List.last(collection.fields).key)}
  end

  defp add_field(_mod, collection, column, _opts) do
    if Collection.field(collection, column["field"]),
      do: {:ok, collection, column},
      else: {:error, Error.invalid([{column["name"], "is not a field of the collection"}])}
  end

  # The names a select or a multi-select does not have yet, added to it.
  defp add_choices(mod, collection, table, columns, opts) do
    Enum.reduce_while(columns, {:ok, collection}, fn column, {:ok, collection} ->
      case add_column_choices(mod, collection, table, column, opts) do
        {:ok, collection} -> {:cont, {:ok, collection}}
        error -> {:halt, error}
      end
    end)
  end

  defp add_column_choices(mod, collection, table, column, opts) do
    field = Collection.field(collection, column["field"])
    choices = Field.choices(field)

    new =
      field.type
      |> choice_names(table, column["index"])
      |> Enum.uniq()
      |> Enum.reject(&Choice.find(choices, &1))

    if new == [],
      do: {:ok, collection},
      else:
        Collections.update_field(
          mod,
          collection,
          field.key,
          %{options: %{choices: choices ++ new}},
          opts
        )
  end

  defp choice_names("select", table, i), do: values(table, i)
  defp choice_names("multi_select", table, i), do: table |> values(i) |> Enum.flat_map(&split/1)
  defp choice_names(_type, _table, _i), do: []

  # The titles of the records relations link to, by title, read once per
  # related collection the actor may link to (`:link_to`).
  defp titles(mod, collection, table, columns, opts) do
    for column <- columns,
        %Field{type: "relation", options: %{"collection_id" => target}} = field <-
          [Collection.field(collection, column["field"])],
        reduce: %{} do
      acc ->
        names =
          table
          |> values(column["index"])
          |> Enum.flat_map(&relation_names/1)
          |> Enum.uniq()

        Map.put(acc, field.key, ids_by_title(mod, target, names, opts))
    end
  end

  defp ids_by_title(_mod, _target, [], _opts), do: %{}

  defp ids_by_title(mod, target, names, opts) do
    with %Collection{} = related <- mod.get_collection(target),
         :ok <- Store.allow(mod, opts, :link_to, related),
         %Field{} = title <- Collection.title_field(related),
         {:ok, records} <- mod.list(related, nil, limit: 100_000) do
      wanted = MapSet.new(names, &String.downcase/1)

      for r <- records,
          t = r.data[title.key],
          is_binary(t),
          MapSet.member?(wanted, String.downcase(t)),
          into: %{},
          do: {String.downcase(t), r.id}
    else
      _ -> %{}
    end
  end

  # Notion's "Title (https://www.notion.so/…)", apart by commas.
  defp relation_names(text) do
    text
    |> String.split(~r/,\s*(?![^()]*\))/)
    |> Enum.map(&(&1 |> String.replace(~r/\s*\(https?:\/\/[^)]*\)\s*$/, "") |> String.trim()))
    |> Enum.reject(&(&1 == ""))
  end

  # A cell's text as the field takes it.
  defp value(_field, "", _titles, _opts), do: {:ok, nil}

  defp value(%Field{type: "number"}, text, _titles, _opts) do
    case number(text) do
      {:ok, {n, _kind}} -> {:ok, n}
      :error -> {:error, "is a number, got: #{inspect(text)}"}
    end
  end

  defp value(%Field{type: "checkbox"}, text, _titles, _opts) do
    down = String.downcase(text)

    cond do
      down in @yes or down == "1" -> {:ok, true}
      down in @no or down == "0" -> {:ok, false}
      true -> {:error, "is yes or no, got: #{inspect(text)}"}
    end
  end

  defp value(%Field{type: "date"} = field, text, _titles, opts) do
    case moment(text, opts) do
      {:ok, {:date, d}} ->
        {:ok, if(field.options["time"], do: NaiveDateTime.new!(d, ~T[00:00:00]), else: d)}

      {:ok, {:datetime, dt}} ->
        {:ok, if(field.options["time"], do: dt, else: NaiveDateTime.to_date(dt))}

      :error ->
        case Type.cast(field, text, opts) do
          {:ok, _} -> {:ok, text}
          error -> error
        end
    end
  end

  defp value(%Field{type: "multi_select"}, text, _titles, _opts), do: {:ok, split(text)}

  defp value(%Field{type: "person"} = field, text, _titles, opts) do
    people = opts[:people] || []
    names = if field.options["multiple"], do: split(text), else: [text]

    ids =
      for name <- names,
          p = Enum.find(people, &person?(&1, name)),
          do: to_string(p.id)

    cond do
      ids == [] -> {:error, "is a person of the notebook, got: #{inspect(text)}"}
      field.options["multiple"] -> {:ok, ids}
      true -> {:ok, hd(ids)}
    end
  end

  defp value(%Field{type: "relation", key: key}, text, titles, _opts) do
    known = Map.get(titles, key, %{})
    names = relation_names(text)
    ids = for n <- names, id = known[String.downcase(n)], do: id

    if length(ids) == length(names),
      do: {:ok, ids},
      else: {:error, "links to records by their titles, some not found in #{inspect(text)}"}
  end

  defp value(%Field{type: "file"}, _text, _titles, _opts),
    do: {:error, "files are not imported"}

  defp value(_field, text, _titles, _opts), do: {:ok, text}

  defp person?(p, name) do
    down = String.downcase(name)
    String.downcase(to_string(p[:name])) == down or String.downcase(to_string(p[:email])) == down
  end
end
