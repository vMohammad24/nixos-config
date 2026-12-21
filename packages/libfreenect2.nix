{
  lib,
  stdenv,
  fetchFromGitHub,
  cmake,
  pkg-config,
  libusb1,
  libjpeg_turbo,
  glfw,
  libGL,
  rocmPackages,
}:
stdenv.mkDerivation {
  pname = "libfreenect2";
  version = "0.2.1";

  src = fetchFromGitHub {
    owner = "OpenKinect";
    repo = "libfreenect2";
    rev = "fd64c5d9b214df6f6a55b4419357e51083f15d93";
    hash = "sha256-v+NQiR9LTQOwr1kgVpGmFSSemiPw4rmdQE/B6ycoLpU=";
  };

  nativeBuildInputs = [cmake pkg-config];

  buildInputs = [
    libusb1
    libjpeg_turbo
    glfw
    libGL
    rocmPackages.clr
  ];

  cmakeFlags = [
    "-DCMAKE_POLICY_VERSION_MINIMUM=3.5"
    "-DENABLE_CXX11=ON"
    "-DENABLE_VAAPI=OFF"
    "-DENABLE_CUDA=OFF"
    "-DBUILD_OPENNI2_DRIVER=OFF"
    "-DBUILD_STREAMER_RECORDER=OFF"
  ];

  postPatch = ''
    substituteInPlace src/opencl_depth_packet_processor.cpp \
      --replace-fail CL_ICDL_VERSION ICDL_VERSION_LOCAL
    substituteInPlace src/opencl_kde_depth_packet_processor.cpp \
      --replace-fail CL_ICDL_VERSION ICDL_VERSION_LOCAL
  '';

  postInstall = ''
    install -Dm755 bin/Protonect $out/bin/Protonect
  '';

  preFixup = ''
    patchelf --set-rpath "$out/lib:${lib.makeLibraryPath [libusb1 libjpeg_turbo glfw libGL rocmPackages.clr stdenv.cc.cc.lib]}" $out/bin/Protonect
  '';

  meta = {
    description = "Open source userspace driver for the Kinect v2";
    homepage = "https://github.com/OpenKinect/libfreenect2";
    license = with lib.licenses; [asl20 mit];
    platforms = lib.platforms.linux;
  };
}
