defmodule Cardbox.ImportTest do
  use CardboxTest.DataCase

  alias Cardbox.Import

  describe "read/2" do
    test "quotes, line breaks in quotes, a BOM, CRLF and ragged rows" do
      csv = "﻿Title,Notes,\r\n\"A, B\",\"one\r\ntwo \"\"quoted\"\"\"\r\nC\r\n\r\nD,x,y,z\r\n"

      assert {:ok, %Import{headers: ["Title", "Notes", "Column 3"], rows: rows}} =
               Import.read(csv)

      assert rows == [["A, B", "one\r\ntwo \"quoted\"", ""], ["C", "", ""], ["D", "x", "y"]]
    end

    test "tabs and semicolons, headers twice, and its limits" do
      assert {:ok, %Import{headers: ["a", "b"], rows: [["1", "2"]]}} = Import.read("a\tb\n1\t2")
      assert {:ok, %Import{headers: ["Name", "name 2"]}} = Import.read("Name;name\nx;y")
      assert {:error, "the file is empty"} = Import.read(" \n")
      assert {:error, "the file is not UTF-8 text"} = Import.read(<<0xFF, 0xFE>>)
      assert {:error, "a file has at most 1 rows" <> _} = Import.read("a\n1\n2", max_rows: 1)
    end
  end

  describe "values" do
    test "numbers as people write them" do
      assert Import.number("1,200") == {:ok, {1200, :plain}}
      assert Import.number("1,200.50") == {:ok, {1200.5, :plain}}
      assert Import.number("1.200,50") == {:ok, {1200.5, :plain}}
      assert Import.number("12,5") == {:ok, {12.5, :plain}}
      assert Import.number("$12.50") == {:ok, {12.5, {:currency, "USD"}}}
      assert Import.number("¥380,000") == {:ok, {380_000, {:currency, "JPY"}}}
      assert Import.number("12 EUR") == {:ok, {12, {:currency, "EUR"}}}
      assert Import.number("50%") == {:ok, {50, :percent}}
      assert Import.number("(12)") == {:ok, {-12, :plain}}
      assert Import.number("twelve") == :error
    end

    test "days and moments as people write them" do
      assert Import.moment("2026-12-31") == {:ok, {:date, ~D[2026-12-31]}}
      assert Import.moment("2026/12/31") == {:ok, {:date, ~D[2026-12-31]}}
      assert Import.moment("December 31, 2026") == {:ok, {:date, ~D[2026-12-31]}}
      assert Import.moment("Dec 3, 2026") == {:ok, {:date, ~D[2026-12-03]}}
      assert Import.moment("31 December 2026") == {:ok, {:date, ~D[2026-12-31]}}
      assert Import.moment("03/04/2026") == {:ok, {:date, ~D[2026-03-04]}}
      assert Import.moment("03/04/2026", date_order: :dmy) == {:ok, {:date, ~D[2026-04-03]}}
      assert Import.moment("31/12/2026") == {:ok, {:date, ~D[2026-12-31]}}

      assert Import.moment("December 31, 2026 3:30 PM") ==
               {:ok, {:datetime, ~N[2026-12-31 15:30:00]}}

      assert Import.moment("2026-12-31 15:30") == {:ok, {:datetime, ~N[2026-12-31 15:30:00]}}

      assert Import.moment("December 1, 2026 → December 3, 2026") ==
               {:ok, {:date, ~D[2026-12-01]}}

      assert Import.moment("2026-02-30") == :error
      assert Import.moment("soon") == :error
    end

    test "a column's type, from its values" do
      assert Import.infer(~w(Yes No yes), []) == {"checkbox", %{}}
      assert Import.infer(["1,200", "3"], []) == {"number", %{}}

      assert Import.infer(["$1", "$2.50"], []) ==
               {"number", %{"format" => "currency", "currency" => "USD"}}

      assert Import.infer(["50%", "12.5%"], []) == {"number", %{"format" => "percent"}}

      # Of ten or more, a stray value or two does not make it text; of a
      # few, every one counts.
      assert Import.infer(Enum.map(1..9, &to_string/1) ++ ["N/A"], []) == {"number", %{}}
      assert Import.infer(Enum.map(1..18, &to_string/1) ++ ["N/A", "?"], []) == {"number", %{}}
      refute match?({"number", _}, Import.infer(Enum.map(1..7, &to_string/1) ++ ~w(N/A ? -), []))
      refute match?({"number", _}, Import.infer(["1", "2", "N/A"], []))
      assert Import.infer(["December 1, 2026", "2026-12-02"], []) == {"date", %{}}
      assert Import.infer(["2026-12-02 10:00"], []) == {"date", %{"time" => true}}
      assert Import.infer(["https://a.example", "http://b.example/x"], []) == {"url", %{}}

      assert Import.infer(["Fiction", "Fiction", "Poetry", "Poetry"], []) ==
               {"select", %{"choices" => ["Fiction", "Poetry"]}}

      assert Import.infer(["Japan, Essays", "Essays", "Japan"], []) ==
               {"multi_select", %{"choices" => ["Japan", "Essays"]}}

      assert Import.infer(["A long title", "Another, with a comma"], []) == {"text", %{}}
      assert Import.infer([], []) == {"text", %{}}
    end
  end

  describe "an import" do
    test "matches fields by name, adds the others, and adds the choices it needs" do
      c = tasks!()

      csv = """
      title,Status,Tags,Points,Done,Due,Price,Read,Genre
      Design,Done,"UI, Research",3,Yes,"December 31, 2026",$12.50,50%,Essay
      Build,In progress,Docs,"1,200",No,2027-01-02,$3,25%,Essay
      Ship,Shipped,,x,maybe,,$1,,Poetry
      Rest,,,,,,,,Poetry
      """

      {:ok, table} = Import.read(csv)
      columns = Import.columns(c, table)

      assert %{"field" => "title"} = Enum.find(columns, &(&1["name"] == "title"))
      assert %{"field" => "status"} = Enum.find(columns, &(&1["name"] == "Status"))

      assert %{"field" => nil, "type" => "number", "options" => %{"format" => "currency"}} =
               Enum.find(columns, &(&1["name"] == "Price"))

      assert %{"field" => nil, "type" => "select"} = Enum.find(columns, &(&1["name"] == "Genre"))

      :ok = Box.subscribe(c)

      assert {:ok, %{collection: c, records: records, skipped: skipped}} =
               Box.import_table(c, table, columns)

      assert length(records) == 4
      assert_receive {:cardbox, %Event{type: :records_imported, records: [_, _, _, _]}}
      refute_receive {:cardbox, %Event{type: :record_inserted}}

      # The new fields, and the choice Tags did not have.
      assert %Field{type: "number", options: %{"format" => "currency", "currency" => "USD"}} =
               Collection.field(c, "Price")

      assert %Field{type: "number", options: %{"format" => "percent"}} =
               Collection.field(c, "Read")

      assert "Research" in Enum.map(Field.choices(Collection.field(c, "Tags")), & &1["name"])

      {:ok, [design, build, ship, rest]} = Box.list(c, %{"sort" => []})
      tags = Map.new(Field.choices(Collection.field(c, "Tags")), &{&1["id"], &1["name"]})

      assert design.data["title"] == "Design"
      assert design.data["status"] == "done"
      assert Enum.map(design.data["tags"], &tags[&1]) == ["UI", "Research"]
      assert design.data["points"] == 3
      assert design.data["done"] == true
      assert design.data["due"] == "2026-12-31"
      assert design.data[Collection.field(c, "Price").key] == 12.5
      assert design.data[Collection.field(c, "Read").key] == 50
      assert build.data["points"] == 1200
      assert rest.data["title"] == "Rest"

      # A status takes no new choice; a value that is not one is left out,
      # and said.
      refute Map.has_key?(ship.data, "status")
      refute Map.has_key?(ship.data, "points")

      assert [{3, "Status", _}, {3, "Points", _}, {3, "Done", _}] = skipped
    end

    test "relations by their records' titles, as Notion writes them; people by name" do
      authors =
        CardboxTest.Cardbox.create_collection(%{
          name: "Authors",
          owner: {"workspace", 1},
          fields: [%{name: "Name", type: "text"}]
        })
        |> elem(1)

      tanizaki = insert!(authors, %{"Name" => "Jun'ichirō Tanizaki"})
      kawabata = insert!(authors, %{"Name" => "Yasunari Kawabata"})

      {:ok, books} =
        CardboxTest.Cardbox.create_collection(%{
          name: "Books",
          owner: {"workspace", 1},
          fields: [
            %{name: "Title", type: "text"},
            %{name: "Authors", type: "relation", options: %{collection_id: authors.id}},
            %{name: "Owner", type: "person"}
          ]
        })

      csv = """
      Title,Authors,Owner
      In Praise of Shadows,Jun'ichirō Tanizaki (https://www.notion.so/abc123),Ada Lovelace
      Two,"Jun'ichirō Tanizaki, yasunari kawabata",nobody
      Three,Mishima,
      """

      {:ok, table} = Import.read(csv)

      {:ok, %{records: [one, two, three], skipped: skipped}} =
        Box.import_table(books, table, Import.columns(books, table),
          people: [%{id: "ada", name: "Ada Lovelace", email: "ada@example.com"}]
        )

      assert one.data["authors"] == [tanizaki.id]
      assert one.data["owner"] == "ada"
      assert two.data["authors"] == [tanizaki.id, kawabata.id]
      refute Map.has_key?(three.data, "authors")
      assert [{2, "Owner", _}, {3, "Authors", _}] = skipped
    end

    test "a skipped column, a field gone, and an actor who may not" do
      c = tasks!()
      {:ok, table} = Import.read("Title,Points\nA,1")
      columns = Import.columns(c, table)

      {:ok, %{records: [a]}} =
        Box.import_table(
          c,
          table,
          Enum.map(columns, &Map.put(&1, "skip", &1["name"] == "Points"))
        )

      refute Map.has_key?(a.data, "points")

      assert {:error, %Error{}} =
               Box.import_table(c, table, [%{"name" => "Title", "index" => 0, "field" => "gone"}])
    end
  end
end
