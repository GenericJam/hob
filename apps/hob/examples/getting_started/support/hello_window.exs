defmodule GettingStarted.HelloWindow.View do
  use Hob.View

  @impl Hob.View
  def render(_assigns) do
    ~HOB"""
    <div class="flex grow items-center justify-center p-8">
      <text class="text-2xl font-semibold">Hello, Hob</text>
    </div>
    """
  end
end

defmodule GettingStarted.HelloWindow.App do
  use Hob.Application

  @impl Hob.Application
  def mount(_args) do
    {:ok,
     [
       window "Hello Hob" do
         size(420, 240)
         root(GettingStarted.HelloWindow.View)
       end
     ]}
  end
end
