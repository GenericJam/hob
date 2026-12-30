defimpl Inspect, for: Hob.Element do
  import Inspect.Algebra

  def inspect(element, opts) do
    id = element.attrs |> Keyword.get(:id) |> optional_id()
    label = element.attrs |> Keyword.get(:label) |> optional_label(opts)

    concat([
      "#Hob.Element<",
      to_doc(element.type, opts),
      id,
      label,
      " attrs=",
      to_string(length(element.attrs)),
      " children=",
      to_string(length(element.children)),
      ">"
    ])
  end

  defp optional_id(nil), do: ""
  defp optional_id(id), do: "##{id}"
  defp optional_label(nil, _opts), do: ""
  defp optional_label(label, opts), do: concat([" label=", to_doc(label, opts)])
end

defimpl Inspect, for: Hob.Text.Buffer do
  import Inspect.Algebra

  def inspect(_buffer, _opts), do: concat(["#Hob.Text.Buffer<resource>"])
end

defimpl Inspect, for: Hob.Text.Snapshot do
  import Inspect.Algebra

  def inspect(snapshot, _opts) do
    concat([
      "#Hob.Text.Snapshot<revision=",
      to_string(snapshot.revision),
      " bytes=",
      to_string(byte_size(snapshot.text)),
      " selections=",
      to_string(length(snapshot.selections)),
      " undo=",
      to_string(snapshot.can_undo),
      " redo=",
      to_string(snapshot.can_redo),
      ">"
    ])
  end
end

defimpl Inspect, for: Hob.Transfer.Payload do
  import Inspect.Algebra

  def inspect(payload, _opts) do
    concat([
      "#Hob.Transfer.Payload<text_bytes=",
      to_string(if(payload.text, do: byte_size(payload.text), else: 0)),
      " external_paths=",
      to_string(length(payload.external_paths)),
      ">"
    ])
  end
end

defimpl Inspect, for: Hob.Runtime.Update do
  import Inspect.Algebra

  def inspect(update, _opts) do
    concat([
      "#Hob.Runtime.Update<revision=",
      to_string(update.revision),
      " events=",
      to_string(length(update.events)),
      " windows=",
      to_string(length(update.snapshot.windows)),
      ">"
    ])
  end
end

defimpl Inspect, for: Hob.Raster do
  import Inspect.Algebra

  def inspect(raster, _opts) do
    concat([
      "#Hob.Raster<",
      to_string(raster.width),
      "x",
      to_string(raster.height),
      " ",
      to_string(raster.format),
      " bytes=",
      to_string(byte_size(raster.data)),
      stride(raster.stride),
      ">"
    ])
  end

  defp stride(nil), do: ""
  defp stride(stride), do: " stride=#{stride}"
end

defimpl Inspect, for: Hob.Snapshot do
  import Inspect.Algebra

  def inspect(snapshot, _opts) do
    concat([
      "#Hob.Snapshot<windows=",
      to_string(length(snapshot.windows)),
      " resources=",
      to_string(map_size(snapshot.resources)),
      ">"
    ])
  end
end

defimpl Inspect, for: Hob.Application.Identity do
  import Inspect.Algebra

  def inspect(identity, opts) do
    concat([
      "#Hob.Application.Identity<id=",
      to_doc(identity.id, opts),
      " name=",
      to_doc(identity.name, opts),
      if(identity.icon, do: concat([" icon=", to_doc(identity.icon, opts)]), else: empty()),
      ">"
    ])
  end
end

defimpl Inspect, for: Hob.Application.Icon do
  import Inspect.Algebra

  def inspect(icon, opts) do
    concat([
      "#Hob.Application.Icon<source=",
      to_doc(icon.source, opts),
      if(icon.description,
        do: concat([" description=", to_doc(icon.description, opts)]),
        else: empty()
      ),
      ">"
    ])
  end
end

defimpl Inspect, for: Hob.WindowSpec do
  import Inspect.Algebra

  def inspect(window, opts) do
    concat([
      "#Hob.WindowSpec<",
      "id=",
      inspect_optional(window.id, opts),
      " key=",
      inspect_optional(window.key, opts),
      " title=",
      to_doc(window.title, opts),
      " size=",
      inspect_optional(window.size, opts),
      " root=",
      inspect_root(window.root, opts),
      ">"
    ])
  end

  defp inspect_optional(nil, _opts), do: "nil"
  defp inspect_optional(value, opts), do: to_doc(value, opts)

  defp inspect_root(nil, _opts), do: "nil"
  defp inspect_root({module, _assigns}, opts), do: to_doc(module, opts)
end

defimpl Inspect, for: Hob.Remote.Transport.TCP.Listener do
  import Inspect.Algebra

  def inspect(listener, _opts) do
    concat(["#Hob.Remote.Transport.TCP.Listener<", to_string(listener.mode), ">"])
  end
end

defimpl Inspect, for: Hob.Remote.Transport.TCP.Connection do
  import Inspect.Algebra

  def inspect(conn, _opts) do
    concat(["#Hob.Remote.Transport.TCP.Connection<", to_string(conn.mode), ">"])
  end
end
