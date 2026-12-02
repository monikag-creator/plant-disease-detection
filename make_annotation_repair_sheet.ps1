$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
$rows=@(Import-Csv 'eda\reports\EMPTY_LABEL_REVIEW.csv')
if($rows.Count -ne 10){throw "Expected 10 empty-label rows; got $($rows.Count)"}
$canvas=[Drawing.Bitmap]::new(1080,5*285)
$g=[Drawing.Graphics]::FromImage($canvas)
$g.Clear([Drawing.Color]::White)
$titleFont=[Drawing.Font]::new('Arial',12,[Drawing.FontStyle]::Bold)
$noteFont=[Drawing.Font]::new('Arial',9)
for($i=0;$i -lt $rows.Count;$i++){
  $r=$rows[$i];$col=$i%2;$row=[Math]::Floor($i/2);$x=10+$col*535;$y=10+$row*285
  $g.FillRectangle([Drawing.Brushes]::Gainsboro,$x,$y,520,270)
  $g.DrawString([IO.Path]::GetFileName($r.Image),$titleFont,[Drawing.Brushes]::Black,$x+8,$y+5)
  $im=[Drawing.Image]::FromFile($r.Image)
  $g.DrawImage($im,$x+8,$y+28,230,230)
  $g.DrawString('Target visible: leaf/foliage; class and box not confident.',$noteFont,[Drawing.Brushes]::Black,$x+250,$y+54)
  $g.DrawString('MANUAL_REVIEW_REQUIRED',$titleFont,[Drawing.Brushes]::DarkRed,$x+250,$y+84)
  $g.DrawString('No bbox or class proposed; none is overlaid.',$noteFont,[Drawing.Brushes]::Black,$x+250,$y+112)
  $g.DrawString("Source size: $($im.Width) x $($im.Height)",$noteFont,[Drawing.Brushes]::Black,$x+250,$y+140)
  $im.Dispose()
}
$canvas.Save('eda\reports\ANNOTATION_REPAIR_VISUAL_REVIEW.jpg',[Drawing.Imaging.ImageFormat]::Jpeg)
$g.Dispose();$canvas.Dispose()
