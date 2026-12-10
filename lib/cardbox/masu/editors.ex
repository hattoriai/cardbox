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
      ~H"""
      <.live_component
        module={Cardbox.Masu.RelationEditor}
        id={"cardbox-relation-#{@relation.field.key}-#{@id}"}
        form_field={@field}
        row={@row}
        relation={@relation}
        label_id={@label_id}
      />
      """
    end
  end

  defmodule Cardbox.Masu.RelationEditor do
    @moduledoc false
    # The search of a relation's editor, in the LiveView's process.
    use Phoenix.LiveComponent

    alias Cardbox.Collection

    @limit 20

    @impl true
    def update(assigns, socket) do
      socket = assign(socket, assigns)

      socket =
        if socket.assigns[:linked] do
          socket
        else
          %{row: row, relation: %{field: field}} = assigns
          ids = row["__data"] |> Map.get(field.key) |> List.wrap()
          titles = (row["__titles"] || %{}) |> Map.get(field.key, [])
          assign(socket, linked: Enum.zip(ids, titles), query: "", results: [])
        end

      {:ok, socket}
    end

    @impl true
    def handle_event("search", %{"value" => query}, socket) do
      {:noreply, assign(socket, query: query, results: search(socket.assigns, query))}
    end

    def handle_event("link", %{"id" => id}, socket) do
      id = String.to_integer(id)
      %{linked: linked, results: results} = socket.assigns

      linked =
        case List.keyfind(results, id, 0) do
          {^id, title} ->
            if List.keymember?(linked, id, 0), do: linked, else: linked ++ [{id, title}]

          nil ->
            linked
        end

      {:noreply, assign(socket, linked: linked, results: List.keydelete(results, id, 0))}
    end

    # The related collection's records whose title (or any text) has the
    # words, without those it links to.
    defp search(_assigns, ""), do: []

    defp search(%{relation: %{cardbox: mod, field: field}, linked: linked}, query) do
      with %Collection{} = related <- mod.get_collection(field.options["collection_id"]),
           title = Collection.title_field(related),
           {:ok, records} <- mod.list(related, %{"search" => query}, limit: @limit) do
        for r <- records,
            not List.keymember?(linked, r.id, 0),
            do: {r.id, (title && r.data[title.key]) || "##{r.id}"}
      else
        _ -> []
      end
    end

    @impl true
    def render(assigns) do
      ~H"""
      <fieldset id={@id} class="cardbox-editor cardbox-relation-editor" aria-labelledby={@label_id}>
        <input type="hidden" name={@form_field.name <> "[]"} value="" />
        <label :for={{id, title} <- @linked} class="cardbox-editor-option">
          <input type="checkbox" name={@form_field.name <> "[]"} value={id} checked />
          <span class="cardbox-link">{title}</span>
        </label>
        <input
          type="search"
          class="cardbox-editor-search"
          placeholder="Search to link"
          aria-label="Search records to link"
          autocomplete="off"
          value={@query}
          phx-keyup="search"
          phx-debounce="200"
          phx-target={@myself}
        />
        <ul :if={@results != []} class="cardbox-editor-results">
          <li :for={{id, title} <- @results}>
            <button type="button" phx-click="link" phx-value-id={id} phx-target={@myself}>
              {title}
            </button>
          </li>
        </ul>
        <p :if={@query != "" and @results == []} class="cardbox-editor-empty">No records found</p>
      </fieldset>
      """
    end
  end
end
