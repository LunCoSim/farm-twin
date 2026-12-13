model SetupPanel "Shows the farm setup page"
  input Real adding = 0 "Open form: 0 none, 1 block, 2 crop, 3 person, 4 machine, 5 adviser";
  output Real displayed;
equation
  displayed = 1;
  annotation(Icon(coordinateSystem(extent={{-100,-100},{100,100}}), graphics={
    Rectangle(extent={{-100,-70},{100,70}}, radius=14, lineColor={70,90,140}, fillColor={232,237,248}, fillPattern=FillPattern.Solid),
    Text(extent={{-90,6},{90,40}}, textString="Farm setup", textColor={70,90,140}),
    Text(extent={{-90,-40},{90,-14}}, textString="panel", textColor={95,105,125})}));
end SetupPanel;
