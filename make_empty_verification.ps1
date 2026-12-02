$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
$target='eda\samples\final_review\empty_labels'
New-Item -ItemType Directory -Force $target | Out-Null
$rows=Import-Csv 'eda\reports\EMPTY_LABEL_REVIEW.csv'
foreach($r in $rows){
  $source=$r.Image
  $labelPath=$r.Label
  $original=[Drawing.Bitmap]::new($source)
  $w=$original.Width; $h=$original.Height
  $copy=[Drawing.Bitmap]::new($w,$h+56)
  $g=[Drawing.Graphics]::FromImage($copy)
  $g.Clear([Drawing.Color]::White)
  $g.FillRectangle([Drawing.Brushes]::DarkSlateBlue,0,0,$w,28)
  $g.DrawString("EMPTY LABEL | $([IO.Path]::GetFileName($source))",[Drawing.Font]::new('Arial',10,[Drawing.FontStyle]::Bold),[Drawing.Brushes]::White,5,5)
  $g.DrawImage($original,0,28,$w,$h)
  $g.FillRectangle([Drawing.Brushes]::DarkSlateBlue,0,$h+28,$w,28)
  $g.DrawString("$w x $h | source label contains no annotation rows",[Drawing.Font]::new('Arial',9,[Drawing.FontStyle]::Bold),[Drawing.Brushes]::White,5,$h+33)
  $dest=Join-Path $target ([IO.Path]::GetFileNameWithoutExtension($source)+'.jpg')
  $copy.Save($dest,[Drawing.Imaging.ImageFormat]::Jpeg)
  $g.Dispose();$original.Dispose();$copy.Dispose()
}
