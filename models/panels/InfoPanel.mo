model InfoPanel "Holds the values the info card beside the field shows"
  output Real displayed;
equation
  displayed = 1;
  annotation(Icon(coordinateSystem(extent={{-100,-100},{100,100}}), graphics={
    Rectangle(extent={{-100,-70},{100,70}}, radius=14, lineColor={70,90,140}, fillColor={232,237,248}, fillPattern=FillPattern.Solid),
    Text(extent={{-90,6},{90,40}}, textString="Info card", textColor={70,90,140}),
    Text(extent={{-90,-40},{90,-14}}, textString="panel", textColor={95,105,125})}));
end InfoPanel;
