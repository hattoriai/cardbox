defmodule Cardbox.Card do
  @moduledoc """
  A record as a card shows it, on a board or in a gallery: its title,
  its cover, and its values as words.

      cover = Cardbox.Card.cover(collection, view, record)
      titles = Cardbox.Card.titles(MyApp.Cardbox, collection, records)

      for {field, text} <- Cardbox.Card.values(collection, view, record, people: people, titles: titles)

  A gallery view (`type: "gallery"`) has its `card_fields` and its
  `cover`, a file field (its first image) or a URL field (the image it
  links to); `size` (`"small"`, `"medium"`, `"large"`), `fit`
  (`"cover"`, `"contain"`) and the cover's `shape` (`"wide"`, `"square"`,
  `"tall"`, as a book's) say how the app draws it.
  """

  alias Cardbox.{Choice, Collection, Field, Record, Type, View}

  @builtin Type.builtin()

  @doc "The record's title: its title field's value, or `Untitled`."
  @spec title(Collection.t(), Record.t()) :: String.t()
  def title(%Collection{} = collection, %Record{} = record) do
    case Collection.title_field(collection) do
      nil -> "Record #{record.id}"
      field -> blank(Map.get(record.data, field.key)) || "Untitled"
    end
  end

  @doc """
  The image of the card: the first image of the view's `cover` (a file
  field), or the link of a URL field, as `%{url, name}`; nil without one.
  """
  @spec cover(Collection.t(), View.t(), Record.t()) :: %{url: String.t(), name: String.t()} | nil
  def cover(%Collection{} = collection, %View{options: options}, %Record{} = record) do
    with ref when is_binary(ref) <- options["cover"],
         %Field{} = field <- Collection.field(collection, ref) do
      image(field, Map.get(record.data, field.key))
    else
      _ -> nil
    end
  end

  defp image(%Field{type: "file"}, files) when is_list(files) do
    Enum.find_value(files, fn file ->
      if is_binary(file["url"]) and String.starts_with?(file["content_type"] || "", "image/"),
        do: %{url: file["url"], name: file["name"] || ""}
    end)
  end

  defp image(%Field{type: "url"}, url) when is_binary(url) and url != "",
    do: %{url: url, name: ""}

  defp image(_field, _value), do: nil

  @doc """
  The card's values, as words: the view's `card_fields` that the record
  has, each `{field, text}`. Options: `people` (`%{id, name}`), and
  `titles` of the records relations link to, by id (`titles/3`), without
  which a relation is how many it links to.
  """
  @spec values(Collection.t(), View.t() | [String.t()], Record.t(), keyword()) ::
          [{Field.t(), String.t()}]
  def values(collection, view_or_fields, record, opts \\ [])

  def values(%Collection{} = collection, %View{options: options}, %Record{} = record, opts),
    do: values(collection, options["card_fields"] || [], record, opts)

  def values(%Collection{} = collection, refs, %Record{} = record, opts) when is_list(refs) do
    people = Map.new(opts[:people] || [], &{to_string(&1.id), &1.name})
    titles = opts[:titles] || %{}

    for ref <- refs,
        field = Collection.field(collection, ref),
        text = text(field, value_of(record, field), people, titles),
        text not in [nil, ""],
        do: {field, text}
  end

  @doc "The titles of the records the records' relations link to, by id, read once."
  @spec titles(module(), Collection.t(), [Record.t()]) :: %{term() => String.t()}
  def titles(mod, %Collection{fields: fields}, records) do
    for %Field{type: "relation", key: key, options: %{"collection_id" => target}} <- fields,
        reduce: %{} do
      acc ->
        ids = records |> Enum.flat_map(&List.wrap(Map.get(&1.data, key))) |> Enum.uniq()
        if ids == [], do: acc, else: Map.merge(acc, mod.titles(target, ids))
    end
  end

  # A type of the app's is told its value as it is kept, as everywhere.
  defp value_of(record, %Field{type: type} = field) when type not in @builtin,
    do: {:kept, Map.get(record.data, field.key)}

  defp value_of(record, field), do: Record.value(record, field)

  defp text(_field, value, _people, _titles) when value in [nil, false, []], do: nil

  defp text(%Field{type: type} = field, id, _people, _titles) when type in ~w(select status) do
    case Choice.find(Field.choices(field), id) do
      %{"name" => name} -> name
      nil -> nil
    end
  end

  defp text(%Field{type: "multi_select"} = field, ids, _people, _titles) do
    choices = Field.choices(field)
    Enum.map_join(ids, ", ", &(Choice.find(choices, &1)["name"] || &1))
  end

  defp text(%Field{type: "person"}, ids, people, _titles) when is_list(ids),
    do: Enum.map_join(ids, ", ", &Map.get(people, &1, &1))

  defp text(%Field{type: "person"}, id, people, _titles), do: Map.get(people, id, id)
  defp text(%Field{type: "checkbox"} = field, true, _people, _titles), do: field.name

  defp text(%Field{type: "file"}, files, _people, _titles),
    do: Enum.map_join(files, ", ", & &1["name"])

  defp text(%Field{type: type} = field, {:kept, value}, _people, _titles)
       when type not in @builtin,
       do: Cardbox.FieldType.text(Type.app_type(type), field, value)

  defp text(%Field{type: "relation"}, ids, _people, titles) when map_size(titles) > 0,
    do: Enum.map_join(ids, ", ", &Map.get(titles, &1, "##{&1}"))

  defp text(%Field{type: "relation"}, ids, _people, _titles), do: "#{length(ids)} linked"

  defp text(%Field{type: "number", options: options}, n, _people, _titles) when is_number(n) do
    case options do
      %{"format" => "percent"} -> number(n) <> "%"
      %{"format" => "currency", "currency" => code} -> number(n) <> " " <> code
      _ -> number(n)
    end
  end

  defp text(_field, %Date{} = date, _people, _titles), do: Calendar.strftime(date, "%-d %b %Y")

  defp text(_field, %DateTime{} = dt, _people, _titles),
    do: Calendar.strftime(dt, "%-d %b %Y %H:%M")

  defp text(_field, value, _people, _titles), do: to_string(value)

  # A number with its thousands apart: 380,000.
  defp number(n) do
    [int | frac] = n |> to_string() |> String.split(".", parts: 2)

    {sign, digits} =
      if String.starts_with?(int, "-"), do: {"-", String.slice(int, 1..-1//1)}, else: {"", int}

    grouped =
      digits
      |> String.reverse()
      |> String.graphemes()
      |> Enum.chunk_every(3)
      |> Enum.map_join(",", &Enum.join/1)
      |> String.reverse()

    Enum.join([sign <> grouped | frac], ".")
  end

  defp blank(""), do: nil
  defp blank(value), do: value
end
