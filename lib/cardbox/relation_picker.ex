if Code.ensure_loaded?(Phoenix.LiveComponent) do
  defmodule Cardbox.RelationPicker do
    @moduledoc """
    The records a relation field links to, in a form: each ticked, to
    untick, and a search of the related collection for others. The form
    posts their ids under `name[]` (an empty list too), as a relation's
    value.

        <.form for={@form} phx-submit="save">
          <.live_component module={Cardbox.RelationPicker} id="authors"
            cardbox={MyApp.Cardbox} field={@authors_field} name="record[authors]"
            linked={[{12, "Jun'ichirō Tanizaki"}]} label_id="authors-label" />
        </.form>

    `linked` are the records it links to now, `{id, title}`
    (`Cardbox.Card.titles/3` gives the titles). `actor` is who searches:
    the related collection is searched only if your module's `allow?/3`
    lets them link to it (`:link_to`). `Cardbox.Masu.table/1` edits a
    relation's cell with it, as its actor.

    A record linked fires the form's change event, as a box ticked does,
    so a form that saves as it changes (`phx-change`) saves it.
    """
    use Phoenix.LiveComponent

    alias Phoenix.LiveView.JS

    alias Cardbox.Collection

    @limit 20

    @impl true
    def update(assigns, socket) do
      # The records ticked are the person's once the picker is open.
      linked = socket.assigns[:linked] || assigns.linked

      {:ok,
       socket
       |> assign(assigns)
       |> assign(linked: linked, query: socket.assigns[:query] || "")
       |> assign_new(:results, fn -> [] end)
       |> assign_new(:actor, fn -> nil end)
       |> assign_new(:added, fn -> [] end)
       |> assign_new(:none, fn -> false end)
       |> assign_new(:label_id, fn -> nil end)}
    end

    @impl true
    def handle_event("search", %{"value" => query}, socket) do
      results = search(socket.assigns, query)

      {:noreply,
       assign(socket, query: query, results: results, none: query != "" and results == [])}
    end

    def handle_event("link", %{"id" => id}, socket) do
      %{linked: linked, results: results} = socket.assigns
      id = to_string(id)

      linked =
        case Enum.find(results, fn {rid, _title} -> to_string(rid) == id end) do
          nil -> linked
          picked -> if picked in linked, do: linked, else: linked ++ [picked]
        end

      results = Enum.reject(results, fn {rid, _title} -> to_string(rid) == id end)
      added = for {rid, _title} <- linked, to_string(rid) == id, do: rid

      {:noreply,
       assign(socket, linked: linked, results: results, added: socket.assigns.added ++ added)}
    end

    # The related collection's records with the words, without those it
    # links to.
    defp search(_assigns, ""), do: []

    defp search(%{cardbox: mod, field: field, linked: linked, actor: actor}, query) do
      with %Collection{} = related <- mod.get_collection(field.options["collection_id"]),
           true <- mod.allow?(actor, :link_to, related),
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
        <input type="hidden" name={@name <> "[]"} value="" />
        <label :for={{id, title} <- @linked} class="cardbox-editor-option">
          <input
            type="checkbox"
            name={@name <> "[]"}
            value={id}
            checked
            phx-mounted={id in @added && JS.dispatch("input")}
          />
          <span class="cardbox-link">{title}</span>
        </label>
        <input
          id={@id <> "-search"}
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
            <%!-- The button goes once linked: the search keeps the focus. --%>
            <button
              type="button"
              phx-click={
                JS.push("link", value: %{id: id}, target: @myself)
                |> JS.focus(to: "#" <> @id <> "-search")
              }
            >
              {title}
            </button>
          </li>
        </ul>
        <p :if={@none} class="cardbox-editor-empty">No records found</p>
      </fieldset>
      """
    end
  end
end
