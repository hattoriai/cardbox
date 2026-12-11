defmodule Cardbox.CardTest do
  use CardboxTest.DataCase

  alias Cardbox.Card

  defp books! do
    {:ok, authors} =
      Box.create_collection(%{
        name: "Authors",
        owner: {"workspace", 1},
        fields: [%{name: "Name", type: "text"}]
      })

    {:ok, books} =
      Box.create_collection(%{
        name: "Books",
        owner: {"workspace", 1},
        fields: [
          %{name: "Title", type: "text"},
          %{name: "Cover", type: "file"},
          %{name: "Link", type: "url"},
          %{name: "Authors", type: "relation", options: %{collection_id: authors.id}},
          %{name: "Read", type: "number", options: %{format: "percent"}},
          %{name: "Price", type: "number", options: %{format: "currency", currency: "JPY"}},
          %{name: "Genre", type: "select", options: %{choices: ["Essay", "Novel"]}}
        ]
      })

    {authors, books}
  end

  test "a gallery view keeps its cover, card fields, size and fit, checked" do
    {_authors, books} = books!()

    {:ok, view} =
      Box.save_view(books, %{
        name: "Covers",
        type: "gallery",
        options: %{
          cover: "Cover",
          card_fields: ["Authors", "Read"],
          size: "large",
          fit: "contain",
          shape: "tall"
        }
      })

    assert view.options == %{
             "cover" => "cover",
             "card_fields" => ["authors", "read"],
             "size" => "large",
             "fit" => "contain",
             "shape" => "tall"
           }

    assert {:ok, _} =
             Box.save_view(books, %{name: "By link", type: "gallery", options: %{cover: "Link"}})

    for options <- [
          %{cover: "Title"},
          %{cover: "Gone"},
          %{size: "huge"},
          %{fit: "stretch"},
          %{shape: "round"}
        ] do
      assert {:error, %Error{}} =
               Box.save_view(books, %{name: "Bad", type: "gallery", options: options})
    end

    # The cover's field deleted: the gallery has none.
    {:ok, books} = Box.delete_field(books, Collection.field(books, "cover"))
    refute Map.has_key?(Box.get_view(books, view.id).options, "cover")
  end

  test "a card's cover, title and values, with relations' titles and numbers in their unit" do
    {authors, books} = books!()
    tanizaki = insert!(authors, %{"Name" => "Jun'ichirō Tanizaki"})

    image = %{
      key: "c.jpg",
      url: "/uploads/c.jpg",
      name: "c.jpg",
      content_type: "image/jpeg",
      bytes: 10
    }

    pdf = %{
      key: "n.pdf",
      url: "/uploads/n.pdf",
      name: "n.pdf",
      content_type: "application/pdf",
      bytes: 10
    }

    book =
      insert!(books, %{
        "Title" => "In Praise of Shadows",
        "Cover" => [pdf, image],
        "Link" => "https://example.com/shadows.jpg",
        "Authors" => [tanizaki.id],
        "Read" => 50,
        "Price" => 1200,
        "Genre" => "Essay"
      })

    view = %View{
      type: "gallery",
      options: %{"cover" => "cover", "card_fields" => ~w(authors read price genre)}
    }

    assert Card.cover(books, view, book) == %{url: "/uploads/c.jpg", name: "c.jpg"}
    assert Card.cover(books, %{view | options: %{"cover" => "link"}}, book).url =~ "shadows.jpg"
    assert Card.cover(books, %{view | options: %{}}, book) == nil
    assert Card.title(books, book) == "In Praise of Shadows"

    titles = Card.titles(Box, books, [book])

    assert [
             {%Field{key: "authors"}, "Jun'ichirō Tanizaki"},
             {_, "50%"},
             {_, "1,200 JPY"},
             {_, "Essay"}
           ] =
             Card.values(books, view, book, titles: titles)

    assert [{_, "1 linked"} | _] = Card.values(books, view, book)
  end
end
