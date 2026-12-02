


CoD.MMButton = InheritFrom(LUI.UIElement)


function CoD.MMButton.new(HudRef, InstanceRef, text)
      local Elem = LUI.UIElement.new()
      Elem:setClass(CoD.MMButton)
      Elem.id = "MMButton"
      Elem.soundSet = "default"

      local TextChild = LUI.UIText.new(Elem, InstanceRef)
      TextChild:setLeftRight(true, true, 0, 0)
      TextChild:setTopBottom(true, true, 0, 0)
      TextChild:setText(text)

      Elem:addElement(TextChild)
		
      return Elem
	
end