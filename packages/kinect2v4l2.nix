{
  lib,
  stdenv,
  fetchFromGitHub,
  libfreenect2,
}:
stdenv.mkDerivation {
  pname = "kinect2v4l2";
  version = "0-unstable-2026-10-01";

  src = fetchFromGitHub {
    owner = "Athoz8";
    repo = "kinecam";
    rev = "38c5b9c6fb7475ba27499f4148230935bc6620a5";
    hash = "sha256-v0vJAF5HJ/pCBj800Zmk1/n7M84jOHpCAwQ9jtealPs=";
  };

  patches = [./kinect-depth.patch];

  buildInputs = [libfreenect2];

  dontConfigure = true;

  buildPhase = ''
    runHook preBuild
    $CXX -O2 camera/kinect2v4l2_multi.cpp -o kinect2v4l2_multi -lfreenect2
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 kinect2v4l2_multi $out/bin/kinect2v4l2_multi
    runHook postInstall
  '';

  meta = {
    description = "Kinect v2 to V4L2 loopback camera streamer";
    homepage = "https://github.com/Athoz8/kinecam";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "kinect2v4l2_multi";
  };
}
