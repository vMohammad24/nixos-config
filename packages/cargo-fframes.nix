{
  rustPlatform,
  fetchurl,
}:
rustPlatform.buildRustPackage rec {
  pname = "cargo-fframes";
  version = "1.5.0";
  src = fetchurl {
    url = "https://static.crates.io/crates/${pname}/${pname}-${version}.crate";
    name = "${pname}-${version}.tar.gz";
    hash = "sha256-7fR2f6xoLK+y+2ch6DQ7yVc1espiDYs1zsuOn2KG9iE=";
  };
  env.FFRAMES_REV = "278376a3f4ec4af1841ca2fa7d098ded788225ca";
  patches = [./fframes-vulkan.patch];
  cargoHash = "sha256-Q3UQIUlFVS2OAz0tu4k/H4qZNvSZh9xotN7U0/der/Q=";
}
