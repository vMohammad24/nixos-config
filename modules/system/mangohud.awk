$1 == "fps" && $2 == "frametime" { samples = 1; next }
samples && $1 ~ /^[0-9]+([.][0-9]+)?$/ && $2 ~ /^[0-9]+([.][0-9]+)?$/ {
  fps += $1
  frames[++n] = $2 + 0
}
END {
  if (!n) {
    print "No samples found. Use the full MangoHud CSV." > "/dev/stderr"
    exit 1
  }
  asort(frames)
  print "# HELP desktop_mangohud_fps Mean FPS across selected MangoHud samples."
  print "# HELP desktop_mangohud_p99_seconds 99th percentile frame time in selected MangoHud samples."
  print "desktop_mangohud_fps", fps / n
  print "desktop_mangohud_p99_seconds", frames[int((99*n + 99)/100)] / 1000
}
