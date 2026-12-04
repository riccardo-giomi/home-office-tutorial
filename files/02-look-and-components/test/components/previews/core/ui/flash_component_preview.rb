class Core::UI::FlashComponentPreview < ViewComponent::Preview
  def notice
    render Core::UI::FlashComponent.new(kind: "notice", message: "Saved")
  end

  def alert
    render Core::UI::FlashComponent.new(kind: "alert", message: "Something went wrong")
  end

  # A notice that carries a title, here the longest one with no space to break at
  def long_title
    render Core::UI::FlashComponent.new(kind: "notice", message: "Marked done: #{"W" * 255}")
  end
end
