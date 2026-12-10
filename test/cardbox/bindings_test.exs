defmodule Cardbox.BindingsTest do
  use CardboxTest.DataCase

  alias Cardbox.Masu.Source
  alias Cardbox.RelationPicker
  alias Masu.Write
  alias Phoenix.LiveView.Socket

  setup do
    collection = tasks!()

    {:ok, collection} =
      Box.add_field(collection, %{
        name: "Blocked by",
        type: "relation",
        options: %{collection_id: collection.id, two_way: true, reverse_name: "Blocks"}
      })

    a =
      insert!(collection, %{
        "Title" => "Design",
        "Status" => "Done",
        "Owner" => "ada",
        "Tags" => ["UI"]
      })

    b =
      insert!(collection, %{"Title" => "Build", "Status" => "In progress", "Blocked by" => [a.id]})

    %{collection: Box.get_collection(collection.id), a: a, b: b}
  end

  describe "Cardbox.Masu" do
    test "a grid's \"me\" is its actor, by the actor's id", %{collection: c} do
      {:ok, view} =
        Box.save_view(c, %{
          name: "Mine",
          query: %{"filter" => %{"field" => "owner", "op" => "eq", "value" => "me"}}
        })

      grid = Cardbox.Masu.grid(Box, c, view: view, actor: {:scope, "ada"})
      {source, opts} = grid[:source]
      state = opts |> source.init([]) |> source.prepare(%Masu.Query{}, [])

      assert source.count(state) == 1
      assert [%{"title" => "Design"}] = source.rows(state, 0, 10)
    end

    test "a source reads the grid's query inside the view's, in the database", %{collection: c} do
      {:ok, view} =
        Box.save_view(c, %{
          name: "Open",
          query: %{
            "filter" => %{"field" => "status", "op" => "in_group", "value" => ["todo", "doing"]}
          }
        })

      people = [%{id: "ada", name: "Ada Lovelace"}]

      source =
        Source.init(
          [mod: Box, collection: c, view_query: view.query, people: people, opts: []],
          []
        )

      state = Source.prepare(source, %Masu.Query{}, [])
      assert Source.count(state) == 1

      assert [%{"title" => "Build", "status" => "In progress", "blocked_by" => "Design"}] =
               Source.rows(state, 0, 10)

      everything =
        Source.init(
          [mod: Box, collection: c, view_query: nil, people: people, opts: []],
          []
        )

      query = %Masu.Query{
        filters: [%Masu.Filter{key: "owner", op: :eq, value: "Ada Lovelace"}],
        sorts: [%Masu.Sort{key: "title"}]
      }

      assert [%{"title" => "Design", "owner" => "Ada Lovelace", "tags" => "UI"}] =
               everything
               |> Source.prepare(query, [])
               |> Source.rows(0, 10)
    end

    test "columns follow the fields, the view's order and its hidden ones", %{collection: c} do
      view = %View{options: %{"columns" => ["status", "title"], "hidden" => ["points"]}}
      [status, title | rest] = Cardbox.Masu.columns(c, view, [%{id: "ada", name: "Ada Lovelace"}])
      assert status[:type] == :enum and status[:values] == ["Not started", "In progress", "Done"]
      assert title[:key] == "title"
      assert Enum.find(rest, &(&1[:key] == "points"))[:hidden]
      assert Enum.find(rest, &(&1[:key] == "owner"))[:values] == ["Ada Lovelace"]
      assert Enum.find(rest, &(&1[:key] == "blocked_by"))[:editable]
    end

    test "columns pin to a side, and show money and percentages", %{collection: c} do
      {:ok, c} =
        Box.add_field(c, %{
          name: "Price",
          type: "number",
          options: %{format: "currency", currency: "JPY"}
        })

      {:ok, c} = Box.add_field(c, %{name: "Share", type: "number", options: %{format: "percent"}})
      view = %View{options: %{"pinned" => %{"title" => "start", "points" => "end"}}}
      columns = Map.new(Cardbox.Masu.columns(c, view), &{&1[:key], &1})

      assert columns["title"][:pinned] == :start
      assert columns["points"][:pinned] == :end
      refute columns["status"][:pinned]
      assert columns["price"][:format] == [style: :currency, currency: "JPY"]
      assert columns["share"][:format] == [style: :unit, unit: "percent"]
      refute columns["points"][:format]
    end

    test "a layout as a view's options", %{collection: _c} do
      layout = %Masu.Layout{
        order: ["status", "title"],
        hidden: ["points"],
        pinned: %{"title" => :start},
        widths: %{"title" => 240}
      }

      assert Cardbox.Masu.layout_options(%{"other" => 1}, layout) == %{
               "other" => 1,
               "columns" => ["status", "title"],
               "hidden" => ["points"],
               "pinned" => %{"title" => "start"},
               "widths" => %{"title" => 240}
             }

      assert Cardbox.Masu.layout_options(%{"hidden" => ["x"]}, %Masu.Layout{order: ["title"]}) ==
               %{"columns" => ["title"]}
    end

    test "a table view keeps its pinned columns, by key, on a side", %{collection: c} do
      {:ok, view} =
        Box.save_view(c, %{
          name: "Pinned",
          options: %{pinned: %{"Title" => "start", "gone" => "end"}}
        })

      assert view.options["pinned"] == %{"title" => "start"}

      assert {:error, %Cardbox.Error{}} =
               Box.update_view(c, view, %{options: %{pinned: %{"title" => "left"}}})

      {:ok, c} = Box.delete_field(c, Cardbox.Collection.field(c, "title"))
      assert Box.get_view(c, view.id).options["pinned"] in [nil, %{}]
    end
  end

  describe "Cardbox.Hakushi" do
    setup %{collection: c} do
      {:ok, view} =
        Box.save_view(c, %{name: "Graph", type: "canvas", options: %{edges: "Blocked by"}})

      %{view: view}
    end

    test "a graph has a node for each record and an edge for each link", %{
      collection: c,
      view: view,
      a: a,
      b: b
    } do
      {:ok, records} = Box.list(c, view)
      graph = Cardbox.Hakushi.graph(c, view, records)

      assert graph.nodes |> Map.keys() |> Enum.sort() ==
               Enum.sort([to_string(a.id), to_string(b.id)])

      assert [%{source: source, target: target}] = Map.values(graph.edges)
      assert {source, target} == {to_string(a.id), to_string(b.id)}
    end

    test "edges drawn and deleted are links; moves are the view's layout; nodes stay", %{
      collection: c,
      view: view,
      a: a,
      b: b
    } do
      c3 = insert!(c, %{"Title" => "Ship"})

      connect = %Hakushi.Change{
        op: :connect,
        edges: [%Hakushi.Edge{id: "new", source: to_string(b.id), target: to_string(c3.id)}]
      }

      assert Cardbox.Hakushi.change(Box, c, view, connect, %{}, []) == :ok
      assert Box.get(c, c3.id).data["blocked_by"] == [b.id]
      assert Box.get(c, b.id).data["blocks"] == [c3.id]

      delete = %Hakushi.Change{op: :delete, nodes: [], edges: ["blocked_by:#{a.id}:#{b.id}"]}
      assert Cardbox.Hakushi.change(Box, c, view, delete, %{}, []) == :ok
      refute Map.has_key?(Box.get(c, b.id).data, "blocked_by")

      move = %Hakushi.Change{op: :move, nodes: [%{id: to_string(a.id), x: 120.4, y: -40}]}
      assert Cardbox.Hakushi.change(Box, c, view, move, %{}, []) == :ok

      assert Box.get_view(c, view.id).options["layout"] == %{
               to_string(a.id) => %{"x" => 120, "y" => -40}
             }

      assert {:error, _} =
               Cardbox.Hakushi.change(
                 Box,
                 c,
                 view,
                 %Hakushi.Change{op: :delete, nodes: [to_string(a.id)], edges: []},
                 %{},
                 []
               )
    end
  end

  describe "Cardbox.Masu.table" do
    import Phoenix.LiveViewTest, only: [rendered_to_string: 1, render_component: 2]
    import Phoenix.Component, only: [sigil_H: 2]

    test "takes Masu's actions, and gives them to the grid", %{collection: c} do
      activate = fn _row -> :ok end
      assigns = %{c: c, activate: activate}

      rendered = ~H"""
      <Cardbox.Masu.table id="tasks" cardbox={Box} collection={@c} actor={{:scope, "ada"}}
        on_row_activate={@activate}>
        <:row_action label="Open the record" navigate={&"/records/#{&1["id"]}"} />
      </Cardbox.Masu.table>
      """

      assert %{on_row_activate: ^activate, row_action: [%{label: "Open the record"}]} =
               grid_assigns(rendered)
    end

    test "filterable={false}: no filter bar, and no column filters; columns still sort", %{
      collection: c
    } do
      assigns = %{c: c}

      plain = ~H"""
      <Cardbox.Masu.table id="tasks" cardbox={Box} collection={@c} actor={{:scope, "ada"}} />
      """

      assert %{filter_bar: true, col: cols} = grid_assigns(plain)
      assert Enum.all?(cols, &(&1.filterable != false))

      rendered = ~H"""
      <Cardbox.Masu.table id="tasks" cardbox={Box} collection={@c} actor={{:scope, "ada"}}
        filterable={false} />
      """

      assert %{filter_bar: false, col: cols} = grid_assigns(rendered)
      assert cols != [] and Enum.all?(cols, &(&1.filterable == false))
      refute Enum.any?(cols, &(&1[:sortable] == false))
    end

    test "save_layout: the person's layout is saved into the view", %{collection: c} do
      {:ok, view} = Box.save_view(c, %{name: "All"})
      assigns = %{c: c, view: view}

      rendered = ~H"""
      <Cardbox.Masu.table id="tasks" cardbox={Box} collection={@c} view={@view}
        actor={{:scope, "ada"}} save_layout />
      """

      %{on_layout: on_layout} = grid_assigns(rendered)

      on_layout.(%Masu.Layout{
        order: ["title", "status"],
        hidden: ["tags"],
        pinned: %{"title" => :start},
        widths: %{"title" => 300}
      })

      assert %{
               "columns" => ["title", "status"],
               "hidden" => ["tags"],
               "pinned" => %{"title" => "start"},
               "widths" => %{"title" => 300}
             } = Box.get_view(c, view.id).options

      plain = ~H"""
      <Cardbox.Masu.table id="tasks" cardbox={Box} collection={@c} view={@view} />
      """

      assert grid_assigns(plain)[:on_layout] == nil
    end

    test "cells of several values edit: a multi-select's ticks, people's, a relation's search", %{
      collection: c,
      a: a,
      b: b
    } do
      {:ok, c} = Box.add_field(c, %{name: "Helpers", type: "person", options: %{multiple: true}})
      people = [%{id: "ada", name: "Ada Lovelace"}, %{id: "bo", name: "Bo"}]
      assigns = %{c: c, people: people}

      rendered = ~H"""
      <Cardbox.Masu.table id="tasks" cardbox={Box} collection={@c} actor={{:scope, "ada"}}
        people={@people} />
      """

      %{col: cols} = grid_assigns(rendered)
      cols = Map.new(cols, &{&1.key, &1})
      assert is_function(cols["tags"].editor, 1) and cols["tags"].editable
      assert is_function(cols["helpers"].editor, 1)
      assert is_function(cols["blocked_by"].editor, 1) and cols["blocked_by"].editable

      # The ticks of a multi-select: its choices, those of the row ticked.
      [row] = Cardbox.Masu.rows(Box, c, [Box.get(c, a.id)], people)
      # As Masu renders it: its cell editor, which calls the editor.
      html =
        render_component(Masu.CellEditor,
          id: "tasks-cell-editor",
          grid: "tasks",
          scope: nil,
          column: Masu.Column.new(Map.drop(cols["tags"], [:inner_block, :__slot__])),
          editor: %{id: a.id, key: "tags", row: row, value: row["tags"], version: 1}
        )

      tags = Map.new(Field.choices(Collection.field(c, "tags")), &{&1["name"], &1["id"]})
      assert html =~ ~s(value="#{tags["UI"]}" checked)
      refute html =~ ~s(value="#{tags["Bug"]}" checked)

      # Saved, as Masu gives a write: ticks, a paste of names, people.
      update = Cardbox.Masu.grid(Box, c, actor: {:scope, "ada"}, people: people)[:on_update]

      write = fn params, before ->
        update.(%Write{
          grid: "tasks",
          op: :update,
          changes: [
            %Write.Change{index: 0, id: a.id, row: row, params: params, before: before}
          ]
        })
      end

      %{results: %{0 => {:ok, _}}} =
        write.(%{"tags" => [tags["Bug"], tags["Docs"], ""]}, %{"tags" => {:version, 1}})

      assert Box.get(c, a.id).data["tags"] == [tags["Bug"], tags["Docs"]]

      %{results: %{0 => {:ok, _}}} = write.(%{"tags" => "UI, Docs"}, %{"tags" => "Bug, Docs"})
      assert Box.get(c, a.id).data["tags"] == [tags["Docs"], tags["UI"]]

      %{results: %{0 => {:ok, _}}} =
        write.(%{"helpers" => "Ada Lovelace, Bo"}, %{"helpers" => nil})

      assert Box.get(c, a.id).data["helpers"] == ["ada", "bo"]

      # As the form posts them: ids, with its blank (an empty list too).
      %{results: %{0 => {:ok, _}}} =
        write.(%{"helpers" => ["", "bo"], "blocked_by" => ["", "#{b.id}"]}, %{
          "helpers" => {:version, 1},
          "blocked_by" => {:version, 1}
        })

      assert %{"helpers" => ["bo"], "blocked_by" => [b_id]} = Box.get(c, a.id).data
      assert b_id == b.id

      %{results: %{0 => {:ok, _}}} =
        write.(%{"blocked_by" => [""]}, %{"blocked_by" => {:version, 1}})

      refute Box.get(c, a.id).data["blocked_by"]

      # A relation's editor searches the related records, without those
      # it links to, and links the one picked.
      [row_b] = Cardbox.Masu.rows(Box, c, [Box.get(c, b.id)], people)

      html =
        render_component(Masu.CellEditor,
          id: "tasks-cell-editor",
          grid: "tasks",
          scope: nil,
          column: Masu.Column.new(Map.drop(cols["blocked_by"], [:inner_block, :__slot__])),
          editor: %{id: b.id, key: "blocked_by", row: row_b, value: nil, version: 1}
        )

      assert html =~ ~s(name="cell[value][]" value="#{a.id}" checked)
      assert html =~ "Design"

      socket = %Socket{
        assigns: %{__changed__: %{}, myself: nil, flash: %{}}
      }

      linked = Enum.zip(row_b["__data"]["blocked_by"], row_b["__titles"]["blocked_by"])

      {:ok, socket} =
        RelationPicker.update(
          %{
            id: "r",
            cardbox: Box,
            field: Collection.field(c, "blocked_by"),
            name: "cell[value]",
            linked: linked,
            label_id: "l"
          },
          socket
        )

      assert socket.assigns.linked == [{a.id, "Design"}]
      {:noreply, socket} = RelationPicker.handle_event("search", %{"value" => "Build"}, socket)
      assert socket.assigns.results == [{b.id, "Build"}]
      {:noreply, socket} = RelationPicker.handle_event("search", %{"value" => "Design"}, socket)
      assert socket.assigns.results == []

      {:noreply, socket} = RelationPicker.handle_event("search", %{"value" => "Build"}, socket)
      {:noreply, socket} = RelationPicker.handle_event("link", %{"id" => b.id}, socket)
      assert socket.assigns.linked == [{a.id, "Design"}, {b.id, "Build"}]

      # The one linked tells the form it changed, as a box ticked does.
      html = socket.assigns |> RelationPicker.render() |> rendered_to_string()
      [_, build] = String.split(html, ~s(value="#{b.id}"))
      assert build =~ ~r/^[^>]*phx-mounted/
      [_, design] = String.split(html, ~s(value="#{a.id}"))
      refute design =~ ~r/^[^>]*phx-mounted/
    end

    # The assigns of the grid (a LiveComponent) the table renders.
    defp grid_assigns(%Phoenix.LiveView.Component{assigns: assigns}), do: assigns

    defp grid_assigns(%Phoenix.LiveView.Rendered{dynamic: dynamic}),
      do: dynamic.(false) |> List.wrap() |> Enum.find_value(&grid_assigns/1)

    defp grid_assigns(_other), do: nil
  end

  describe "Cardbox.Narabe" do
    import Phoenix.LiveViewTest, only: [rendered_to_string: 1]
    import Phoenix.Component, only: [sigil_H: 2]

    setup %{collection: c} do
      {:ok, view} =
        Box.save_view(c, %{
          name: "Board",
          type: "board",
          options: %{group_by: "Status", card_fields: ["Owner", "Tags"]}
        })

      %{view: view}
    end

    defp move_params(ids, parent, side \\ nil),
      do:
        Map.merge(
          %{"v" => 1, "ids" => Enum.map(ids, &to_string/1), "parent" => parent},
          side || %{}
        )

    test "a column for each choice, and one for the records with none", %{collection: c} do
      field = Cardbox.Collection.field(c, "Status")
      {:ok, records} = Box.list(c, %{})

      assert Enum.map(Cardbox.Narabe.columns(field, records), & &1.id) ==
               ~w(not_started in_progress done)

      none = insert!(c, %{"Title" => "Loose"})
      assert Cardbox.Narabe.column_of(none, field) == "none"

      assert List.last(Cardbox.Narabe.columns(field, [none | records])) ==
               %{id: "none", name: "No status", color: "gray"}

      people = [%{id: "ada", name: "Ada Lovelace"}]
      owner = Cardbox.Collection.field(c, "Owner")

      assert Cardbox.Narabe.columns(owner, records, people) ==
               [%{id: "ada", name: "Ada Lovelace", color: "gray"}] ++
                 [%{id: "none", name: "No owner", color: "gray"}]

      done = Cardbox.Collection.field(c, "Done")
      assert Enum.map(Cardbox.Narabe.columns(done, records), & &1.id) == ~w(yes no)
    end

    test "a card moved to another column takes its value and its place", %{
      collection: c,
      view: view,
      a: a,
      b: b
    } do
      todo = insert!(c, %{"Title" => "Write", "Status" => "Not started"})

      # Build goes to Done, before Design.
      params = move_params([b.id], "done", %{"before" => to_string(a.id)})
      assert Cardbox.Narabe.move(Box, c, view, params, actor: "ada") == :ok
      assert Box.get(c, b.id).data["status"] == "done"
      assert Box.get(c, b.id).updated_by == "ada"
      assert titles(c, view) == ["Build", "Design", "Write"]

      # Write goes to the column of none: no status.
      assert Cardbox.Narabe.move(Box, c, view, move_params([todo.id], "none")) == :ok
      refute Map.has_key?(Box.get(c, todo.id).data, "status")

      # Within a column, only its place changes: no update.
      Box.subscribe(c)
      params = move_params([a.id], "done", %{"before" => to_string(b.id)})
      assert Cardbox.Narabe.move(Box, c, view, params) == :ok
      assert_received {:cardbox, %Cardbox.Event{type: :record_moved}}
      refute_received {:cardbox, %Cardbox.Event{type: :record_updated}}
      assert titles(c, view) == ["Design", "Build", "Write"]
    end

    test "a checkbox's columns tick and untick", %{collection: c, a: a} do
      {:ok, view} =
        Box.save_view(c, %{name: "Done?", type: "board", options: %{group_by: "Done"}})

      assert Cardbox.Narabe.move(Box, c, view, move_params([a.id], "yes")) == :ok
      assert Box.get(c, a.id).data["done"] == true
      assert Cardbox.Narabe.move(Box, c, view, move_params([a.id], "no")) == :ok
      refute Map.has_key?(Box.get(c, a.id).data, "done")
    end

    test "a move that is no move, of columns, or of a record gone is refused", %{
      collection: c,
      view: view
    } do
      assert {:error, :invalid_move} = Cardbox.Narabe.move(Box, c, view, %{"v" => 1})

      assert {:error, :invalid_move} =
               Cardbox.Narabe.move(Box, c, view, move_params(["x"], "done"))

      assert {:error, "The columns are" <> _} =
               Cardbox.Narabe.move(
                 Box,
                 c,
                 view,
                 Map.put(move_params(["done"], nil), "columns", true)
               )

      assert {:error, "That record is gone."} =
               Cardbox.Narabe.move(Box, c, view, move_params([999_999], "done"))

      assert %{error: "refused", message: "That record is gone."} =
               Narabe.Live.reply(
                 Cardbox.Narabe.move(Box, c, view, move_params([999_999], "done"))
               )
    end

    test "the board draws its columns and cards", %{collection: c, view: view} do
      {:ok, records} = Box.list(c, view)
      assigns = %{c: c, view: view, records: records}

      html =
        rendered_to_string(~H"""
        <Cardbox.Narabe.board id="board" collection={@c} view={@view} records={@records}
          people={[%{id: "ada", name: "Ada Lovelace"}]} on_move="move" />
        """)

      assert html =~ ~s(phx-hook="Narabe")
      assert html =~ "Not started"
      assert html =~ "In progress"
      assert html =~ "<strong>Design</strong>"
      assert html =~ "Ada Lovelace"
      assert html =~ "UI"
    end

    test "gives a card's values, for a card of the app's own", %{collection: c, view: view} do
      {:ok, records} = Box.list(c, view)
      design = Enum.find(records, &(&1.data["title"] == "Design"))

      assert [{%{name: "Owner"}, "Ada Lovelace"} | _] =
               Cardbox.Narabe.card_values(c, view, design, [%{id: "ada", name: "Ada Lovelace"}])
    end
  end
end
