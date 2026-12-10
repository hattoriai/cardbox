if Code.ensure_loaded?(Masu.Source) do
  defmodule Cardbox.Masu.Editors do
    @moduledoc false
    # The editors of `Cardbox.Masu.table/1`'s cells of several values, as
    # Masu's editors of the app's own (a form under the cell): what they
    # post under `cell[value][]` is the cell's new list.
    use Phoenix.Component

    # A list to tick: a multi-select's choices, or the people. Each
    # option is %{id, name, color}.
    def ticks(assigns) do
      # Masu calls an editor with a plain map, not a component's assigns:
      # no `assign/3` here, and no `attr` (its defaults assign).
      assigns =
        Map.put(assigns, :chosen, assigns.row["__data"] |> Map.get(assigns.key) |> List.wrap())

      ~H"""
      <fieldset class="cardbox-editor" aria-labelledby={@label_id}>
        <input type="hidden" name={@field.name <> "[]"} value="" />
        <label :for={o <- @options} class="cardbox-editor-option">
          <input type="checkbox" name={@field.name <> "[]"} value={o.id} checked={o.id in @chosen} />
          <span class="cardbox-choice" data-color={o.color}>{o.name}</span>
        </label>
        <p :if={@options == []} class="cardbox-editor-empty">No choices yet</p>
      </fieldset>
      """
    end

    # A relation: the records it links to, to untick, and a search of the
    # related collection for others.
    def relation(assigns) do
      key = assigns.relation.field.key
      ids = assigns.row["__data"] |> Map.get(key) |> List.wrap()
      titles = (assigns.row["__titles"] || %{}) |> Map.get(key, [])
      assigns = Map.put(assigns, :linked, Enum.zip(ids, titles))

      ~H"""
      <.live_component
        module={Cardbox.RelationPicker}
        id={"cardbox-relation-#{@relation.field.key}-#{@id}"}
        cardbox={@relation.cardbox}
        actor={@relation[:actor]}
        field={@relation.field}
        name={@field.name}
        linked={@linked}
        label_id={@label_id}
      />
      """
    end
  end
end
