model AuditPanel "Which audit documents are recorded, set by the farm log script"
  input Real e0 = 0, e1 = 0, e2 = 0, e3 = 0, e4 = 0, share = 0;
  output Real displayed;
equation
  displayed = 1;
  annotation(Icon(coordinateSystem(extent={{-100,-100},{100,100}}), graphics={
    Rectangle(extent={{-100,-70},{100,70}}, radius=14, lineColor={70,90,140}, fillColor={232,237,248}, fillPattern=FillPattern.Solid),
    Text(extent={{-90,6},{90,40}}, textString="Audit", textColor={70,90,140}),
    Text(extent={{-90,-40},{90,-14}}, textString="panel", textColor={95,105,125})}));
end AuditPanel;
