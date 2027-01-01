defmodule Hob.Tailwind.UnknownClassTest do
  use ExUnit.Case, async: true

  alias Hob.Tailwind
  alias Hob.Tailwind.UnknownClass

  @unknown ~w(
    grid-cols-none col-span-0 col-start-2 z-10 fixed overflow-visible  divide-y    
    self-end place-items-center line-clamp-2 inline    
    w-screen h-screen   border-t-red-500 border-solid border-wide ring-2 shadow-inner  uppercase
    p-large m-wide w-wide  size-wide top-wide gap-x-wide basis-wide  text-huge text-rde-500 text-red
    bg-rde-500 rounded-huge rounded-t-huge  leading-loos opacity-200 itms-center flex-column
    hover:bg-rde-500 hover:p-2 disabled:opacity-50 dark:bg-black card
  )

  test "every class that a message says to write is one that hob knows" do
    for class <- @unknown do
      assert Tailwind.normalize(class).unknown == [class]
      message = UnknownClass.message(class)
      assert message =~ "hob has no class #{class}"

      written =
        Regex.scan(~r/class="([^"]*)"/, message) ++ Regex.scan(~r/did you mean (.*)\?/, message)

      for [_all, classes] <- written,
          do: assert(Tailwind.normalize(classes).unknown == [], message)
    end
  end

  test "a class of Tailwind isn't taken for another that looks like it" do
    for class <- ~w(
          whitespace-pre whitespace-pre-wrap justify-items-center justify-stretch font-thin font-mono
          cursor-auto cursor-none cursor-context-menu grow-3 shrink-3 drop-shadow content-center order-1 inline
        ),
        do: refute(UnknownClass.message(class) =~ "did you mean")
  end

  test "disabled: has a way of its own, if hob knows the class behind it" do
    assert UnknownClass.message("disabled:flex") =~ ~s(write class={[@disabled && "flex"]})
    assert UnknownClass.message("disabled:foo") == "hob has no class foo"
  end

  test "it says what was meant, if that is likely" do
    for {class, meant} <- [
          {"itms-center", "items-center"},
          {"text-rde-500", "text-red-500"},
          {"text-red", "text-red-500"},
          {"hover:bg-rde-500", "hover:bg-red-500"}
        ],
        do:
          assert(
            UnknownClass.message(class) == "hob has no class #{class}; did you mean #{meant}?"
          )

    assert UnknownClass.message("card") == "hob has no class card"
  end
end
