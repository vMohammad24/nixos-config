{
  lib,
  osConfig,
  ...
}: let
  isDesktop = osConfig.myConfig.isDesktop;
in {
  programs.framr = lib.mkIf isDesktop {
    enable = true;
    settings = {
      default_uploader = "nest.rip";
      default_action = "UploadAndCopy";
      default_capture = "Area";
      default_screen = 1;

      recording = {
        encoder = "AV1";
        container = "WebM";
        bitrate = 8000;
        fps = 60;
        keyframe_interval = 120;
        tune = "Zerolatency";
        speed = "Veryfast";
      };

      uploaders = [
        {
          name = "nest.rip";
          request_method = "POST";
          request_url = "https://nest.rip/api/files/upload";
          parameters = [];
          headers = [["Authorization" "file:/run/agenix/nest_api_key"]];
          body_type = "FormData";
          arguments = [];
          file_form_name = "files";
          output_url = "{json:fileURL}";
          error_message = "{json:message}";
        }
      ];
    };
  };
}
