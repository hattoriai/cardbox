if Code.ensure_loaded?(Masu.Source) do
  defmodule Cardbox.Masu.Editors do
    @moduledoc false
    # The editors of `Cardbox.Masu.table/1`'s cells of several values, as
    # Masu's editors of the app's own (a form under the cell): what they
    # post under `cell[value][]` is the cell's new list.
    use Phoenix.Component

    # A list to tick: a multi-select's choices, or the people. Each
    # option is %{id, name, color}.
    attr(:field, Phoenix.HTML.FormField, required: true)
    attr(:row, :map, required: true)
    attr(:key, :string, required: true)
    attr(:options, :list, required: true)
    attr(:label_id, :string, required: true)
    attr(:rest, :global)

    def ticks(assigns) do
      assigns =
        assign(assigns, :chosen, assigns.row["__data"] |> Map.get(assigns.key) |> List.wrap())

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
    attr(:field, Phoenix.HTML.FormField, required: true)
    attr(:row, :map, required: true)
    attr(:id, :any, required: true)
    attr(:relation, :map, required: true)
    attr(:label_id, :string, required: true)
    attr(:rest, :global)

    def relation(assigns) do
      key = assigns.relation.field.key
      ids = assigns.row["__data"] |> Map.get(key) |> List.wrap()
      titles = (assigns.row["__titles"] || %{}) |> Map.get(key, [])
      assigns = assign(assigns, :linked, Enum.zip(ids, titles))

      ~H"""
      <.live_component
        module={Cardbox.RelationPicker}
        id={"cardbox-relation-#{@relation.field.key}-#{@id}"}
        cardbox={@relation.cardbox}
        field={@relation.field}
        name={@field.name}
        linked={@linked}
        label_id={@label_id}
      />
      """
    end
  end
end
