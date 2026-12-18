{
  lib,
  python313,
  fetchurl,
  autoPatchelfHook,
  stdenv,
  zlib,
  openssl,
  runCommand,
}:
let
  # pip install --dry-run --ignore-installed --only-binary=:all: --report pins.json 'hindsight-api-slim[local-onnx]==1.3.2'
  wheels =
    lib.mapAttrsToList
      (
        path: sha256:
        fetchurl {
          url = "https://files.pythonhosted.org/packages/${path}";
          inherit sha256;
        }
      )
      {
        "72/15/504337e302d070bd2ff2f39418bb17d2ad73c662c403a4f37cb4e5c5b237/agent_detector-2.0.0-py3-none-any.whl" =
          "22c6a1c9c23894a12f55aea625f060b8d3330fba774de72d02d5442bb580417f";
        "ea/73/b5d7be849e1ab0abe43a3f6cf6bcc962b9089173bda24de7a2ee1c5a31f4/aiofile-3.14.0-py3-none-any.whl" =
          "24e86426f7717000016a99635561a7c2c010ec4ff8effdaf3a3b3f5ed3a01326";
        "71/43/1947f06babed6b3f1d7f38b0c767f52df66bfb2bc10b468c4a7de9eceff2/aiohappyeyeballs-2.7.1-py3-none-any.whl" =
          "9243213661e29250eb41368e5daa826fc017156c3b8a11440826b2e3ed376472";
        "32/51/395d225ef36f5a50d8e548dcd3141bfdbcd31fb6eed859022c573d2c4d66/aiohttp-3.14.5-cp313-cp313-manylinux2014_x86_64.manylinux_2_17_x86_64.manylinux_2_28_x86_64.whl" =
          "1ffa3a523a36d8628f98c06492ae16a31a23d14c0b4ec721757b477319f656d6";
        "fb/76/641ae371508676492379f16e2fa48f4e2c11741bd63c48be4b12a6b09cba/aiosignal-1.4.0-py3-none-any.whl" =
          "053243f8b92b990551949e63930a839ff0cf0b0ebbe0597b0f3fb19e1a0fe82e";
        "11/3c/8740f5b4e1bd57333e4f84265b9b6363da4f7cf70f5622dd1e2fde7a0bd5/alembic-1.20.1-py3-none-any.whl" =
          "9970712cfb81ea26c8658d378aaa5b8f6ff9146e5bb111d70497c164016cf598";
        "5e/b1/9530d6bee606979d54501adcc767d958a38929827f11a524b0d93429d2ad/annotated_doc-0.0.7-py3-none-any.whl" =
          "6bc31bbbec6dfaaedc1676dbc11dbda96fe22a2b5c400e9ebad113fec44a9dc6";
        "99/91/8acff4f5e50511b911bbccb72b8628a49c68ce14148cd9f6431094859a90/annotated_types-0.8.0-py3-none-any.whl" =
          "f072f4d804ea359e4eaf198b1af7a8b0943881a87f31bb764f8bf219bb9419e0";
        "4c/05/20169d4d7813040299754fe2a63bbbf6f99c00507a4fd9dfb804738d80a6/anthropic-2.22.0-py3-none-any.whl" =
          "0c32bd48c16284937c6965780c13ae0a4116e87c68edb91fe95aad726135d062";
        "a9/16/7757fb84c819accc7d7e9af5291b261e4abb8627ee040f99e7d35ef2457a/anyio-4.16.0-py3-none-any.whl" =
          "c66ae634e0b8228396b801741beb3294326d4b6102f7bba4041c0dfb58c29026";
        "22/62/76b8e809b368d014dc5bca2da3ff766ffeb23b583eab3de8a34f40fcedb1/asgiref-3.14.0-py3-none-any.whl" =
          "45b323f140cf35211151344b25541a7221a54ac103353dff0eb9ef3a70817bf9";
        "1f/64/b00ef3fc0d861c28a1937f08d2c7f6e6119c152b414d50fa800c3aee83b5/asyncpg-0.32.0-cp313-cp313-manylinux2014_x86_64.manylinux_2_17_x86_64.manylinux_2_28_x86_64.whl" =
          "4cec40b66a36b14921c155db78631cd96ed00e225fdf38dd5532e9aef350a498";
        "64/b4/17d4b0b2a2dc85a6df63d1157e028ed19f90d4cd97c36717afef2bc2f395/attrs-26.1.0-py3-none-any.whl" =
          "c647aa4a12dfbad9333ca4e71fe62ddc36f4e63b2d260a37a8b83d2f043ac309";
        "76/d0/699367b4ff583f98c030297382296c7b272bfe16be0084f7db572856c613/authlib-1.9.12-py2.py3-none-any.whl" =
          "a280b16ca395aedf037c8e0137349f2302369a8f0b07b66cf184c9b10f7108e0";
        "1c/cb/2f6aa982e2860c1156830db3da7f823b71784ed7d533ca289ea9b6c6347a/beartype-0.23.1-py3-none-any.whl" =
          "4461b4dc57e3fdd6c8a8464b22cf118002eea107c33e9fef651c69068ab3cce3";
        "88/c6/92fcd42f1ba33e1184263f25bfabf3d27c383410470f169e4b8163bf9c17/beautifulsoup4-4.15.0-py3-none-any.whl" =
          "d6f88de62e1d4e38ecb1077eb9724cd0eff29d2a08ca16a401e9b9e93f117cf9";
        "0c/5d/f67126dbd8d4792f6d99c1bb4cb74c0796b8a07dcb34da966aa10c595d8f/boto3-1.45.3-py3-none-any.whl" =
          "814c585630223140830d721bfcf989db9fa508392c72bf13238f9bf370131d26";
        "ff/02/bed074e76f64497ddc3f83399b40fd765e154b9c66610981b1083d341760/botocore-1.45.3-py3-none-any.whl" =
          "b79df35b609a8452267bacc640665f7a6cfe70a40676320cdbad727ec8a0efda";
        "36/4b/7d68cdacd9a19501d2adf5d3a1f67e8cc841b807492a85dc56fd3a75d104/cachetools-7.3.6-py3-none-any.whl" =
          "93d62f8014df81de88139ebf3dff42534e0d448f69369d1817d9f4eca11f0162";
        "d8/7e/3ce4bb305626c3232ce75e770bbc3465e21c1ebdbf5795bf4a48e97b4208/caio-1.0.0-cp313-cp313-manylinux_2_34_x86_64.whl" =
          "5a9bbd43d0f0a40cb3b9b633daeb737320d9e7408c27676a667d7a67da6f162b";
        "6d/39/5eec3296860b94ac20bb8ed807725b88f6adfab3f343df592afd975f5f86/certifi-2026.11.20-py3-none-any.whl" =
          "7422df25243767b9877031a2248cb14d09ddac9beee846f4cef3d5c9191d488f";
        "95/95/86342356ff5953b3fb06f7ef7c5bee212d45e770abc7218d451b9148313c/cffi-2.1.1-cp313-cp313-manylinux2014_x86_64.manylinux_2_17_x86_64.whl" =
          "a931079504ecc49efed7744c476a5c343a92fabf66dec2db95edb1b2fdc770e2";
        "21/59/0a22abdaa8c34c1daa886001c3f238e9b09dbaeaa75febf7f8f203520774/charset_normalizer-3.5.3-cp313-cp313-manylinux1_x86_64.manylinux_2_28_x86_64.manylinux_2_5_x86_64.whl" =
          "656b9744bac4493561d28b56d7d646afd7a8471254ef7004d849aa8368020037";
        "54/24/fd99728c08003c18701bc1994d224a72f403bf89e598066dfaebdccf20d1/claude_agent_sdk-0.2.199-py3-none-manylinux_2_17_x86_64.whl" =
          "bca8dac87bbc664baeb65aa163175d54714d6c300cc54041cbfd2a450747563b";
        "31/7d/164b7ffc8624fe9efb4221bf9af485d5c1e41b9ae118045d2b6dc5457d8b/click-8.5.1-py3-none-any.whl" =
          "8bb5376d2006950386f8c6427613334a2acadc5f559cb80e638d00b4df957e37";
        "d5/e1/3714a2f371985215c219c2a70953d38e3eed81ef165aed061d21de0e998b/cobble-0.1.4-py3-none-any.whl" =
          "36c91b1655e599fd428e2b95fdd5f0da1ca2e9f1abb0bc871dec21a0e78a2b44";
        "9e/52/cedfe55ce3cd54e987424e4a625eef899cfde8c4b7a5f7c8119b743cfe18/cohere-7.4.0-py3-none-any.whl" =
          "10b47d787c5bec8e37515e3330723833da04533d4e3f30aec3ba34fd3a942b82";
        "49/27/426679d0bdd258206ad084c5edef29c317a8f645494d7e356f0c96a92ebc/croniter-8.0.0-py3-none-any.whl" =
          "db08329d111d4f2d1e9265427430f3f885336d97fdf82635c9913e8fabc651bf";
        "fa/c2/26ca25185c0c1c42b6fbb1ec514c6fdf139be1d791c9071fd36d88987503/cryptography-51.0.1-cp311-abi3-manylinux_2_34_x86_64.whl" =
          "17805e0fa1d90997b0841d4091e7f96b333af9ad5807f6dfee3ea2e630f5ed54";
        "dc/0e/b813ef2712bb82375135e1e35e79aa06cdcb4f607c1ac2a990a67a7bee62/cyclopts-5.8.0-py3-none-any.whl" =
          "1a38ede83ede03f283a152f17d2f55c6d661a13b035855e83ab57d8c8ae3e80b";
        "81/f0/1efe5925fb65ba58628656ae19bea27764f6e6817ecbc756c98746fce8e1/dateparser-1.5.1-py3-none-any.whl" =
          "1d312d2dbc3cddd61fe96d336af733b54bd01d7beb5657a432c7d1c2a144a5c8";
        "07/6c/aa3f2f849e01cb6a001cd8554a88d4c77c5c1a31c95bdf1cf9301e6d9ef4/defusedxml-0.7.1-py2.py3-none-any.whl" =
          "a352e7e428770286cc899e2542b6cdaedb2b4953ff269a210103ec58f6198a61";
        "61/fe/a245e1d579e7abf47208f7c1ce5684caa2cd956ede5ff646d66d0299d9e8/detect_installer-0.2.1-py3-none-any.whl" =
          "87e2ce7d05cb108b178f8e45bb80d3d88c0cb4b397983345c18ad6562e02e620";
        "12/b3/231ffd4ab1fc9d679809f356cebee130ac7daa00d6d6f3206dd4fd137e9e/distro-1.9.0-py3-none-any.whl" =
          "7bffd925d65168f85027d8da9af6bddab658135b840670a223589bc0c8ef02b2";
        "1e/0c/5346358b3a20275d256978c35203ddc2c8617f78c1b23795b79ba22ced6d/dnspython-2.9.2-py3-none-any.whl" =
          "af15f7d385a6ae2fb35a796fde2138004c8c42c7389090e2addc83e3b3340fd8";
        "a7/5f/ed01f9a3cdffbd5a008556fc7b2a08ddb1cc6ace7effa7340604b1d16699/docstring_parser-0.18.0-py3-none-any.whl" =
          "b3fcbed555c47d8479be0796ef7e19c2670d428d72e96da63f3a40122860374b";
        "b8/8b/99e715c59560afa0bf68f21ed16eec794d94293945f57934b70c5255d741/email_validator-2.4.0-py3-none-any.whl" =
          "4454e41c4e1c6b6caee34a1dc71d5e736791562be8fd179b02e298f796522684";
        "c1/8b/5fe2cc11fee489817272089c4203e679c63b570a5aaeb18d852ae3cbba6a/et_xmlfile-2.0.0-py3-none-any.whl" =
          "7a91720bc756843502c3b7504c77b8fe44217c85c537d85037f0f536151b2caa";
        "a0/7d/0fb19ccdf794c448141461180d5992c50402f69f8515a801bfac7ad65f45/exceptiongroup-1.3.2-py3-none-any.whl" =
          "41c6a70dfec22050d3d8b43386b059a4dc0bca3f3d40a40971cb206fff1785af";
        "5e/96/f77bb3a0a3fdaa6877bbe4cebf2b9792e495a267c3ded1483fe73f296b58/fastapi-0.168.3-py3-none-any.whl" =
          "8e53f25ff06f116f30b2478938bce798b8456b2c0ae0d3ef91939ae423226fcb";
        "c3/3a/55c60f574ee03db3b11a21ea42f4f784e36163c22b2800eebc725f23f028/fastapi_cli-0.0.34-py3-none-any.whl" =
          "4a1185b66308c7543e98957426a8ecd205d58853514cb9a68c78066f2e6e467b";
        "db/87/9850057d79ffd53de9fd64b7af43b6b9e7a305e88f2bc299f8ddb68ad54c/fastapi_cloud_cli-0.29.3-py3-none-any.whl" =
          "0e0f431db0a78a92412f821616eb84324cc1da06b1510292327523e8fe4a7c79";
        "0c/7b/68e681a12232ca2dc46d7d6de0c0fbe770137a204e4a3c0b5864a9548d67/fastar-0.12.0-cp313-cp313-manylinux_2_17_x86_64.manylinux2014_x86_64.whl" =
          "e2bfad69679111e4567d4bad41fd795071c9335cd94bc0f26e24b7d19e95c9b1";
        "38/bd/a1967d9f22e97018ff08b6d3b97c11b7aaef060cdc01a0516854e83ac9bb/fastavro-1.14.0-cp313-cp313-manylinux2014_x86_64.manylinux_2_17_x86_64.manylinux_2_28_x86_64.whl" =
          "114661bc875a796473420bda64b1a6d13f439fc2477e8f4de3a64e4dfb450766";
        "4d/b3/2d68d43ce06b05d32bd4984d58c6e061e527bd0eddc4a3eb9d252757798f/fastmcp-3.4.16-py3-none-any.whl" =
          "1a91eb399693d1ecb55a929056f5f2104c451886e4d6267d770dafaffee813ff";
        "7a/ac/4bee8045f93995a0a4d2ce14f6161b3182563263f05e81f5c0e0f7723a07/fastmcp_slim-3.4.16-py3-none-any.whl" =
          "fe91999bce5432e684a226b729c6d7725522d8b4fe78e4d33e62bd4096d14b9e";
        "f0/d3/8ce11827c783affffd5bd4d6378b28eb6cc6d2ddf41474006b8d62e7448e/fastuuid-0.14.0-cp313-cp313-manylinux_2_17_x86_64.manylinux2014_x86_64.whl" =
          "33e678459cf4addaedd9936bbb038e35b3f6b2061330fd8f2f6a1d80414c0f87";
        "61/fe/ff61ca3deea39427f160258a1ab5219db9058893e3eca33f62c881d43614/filelock-4.6.2-py3-none-any.whl" =
          "115d34506566898db8d5ff1e2a09a7a5714442ba3e85c9865bd8fa77d7ce3a05";
        "e6/7f/bcc7654037a71c703a330be75a85a76b0b548c8d0edbfe092a662d268724/flatbuffers-26.12.11-py3-none-any.whl" =
          "d66fbef33012bcb895eed8254f91ced8c3d5ef4ed6019ae3fe96195edd53e6b3";
        "d5/4e/e4691508f9477ce67da2015d8c00acd751e6287739123113a9fca6f1604e/frozenlist-1.8.0-cp313-cp313-manylinux1_x86_64.manylinux_2_28_x86_64.manylinux_2_5_x86_64.whl" =
          "fb30f9626572a76dfe4293c7194a09fb1fe93ba94c7d4f720dfae3b646b45027";
        "6c/c0/a98505f18594f1bce828bb159cec0fcf9860562f1a2c85913409fc8f3d9e/fsspec-2026.9.0-py3-none-any.whl" =
          "8dd6e646e99ea382bd85f97a45e6b526a442d79423a7dc673f1e2756d05fcb5f";
        "d6/1a/9da1f7dcf98bdbe842ce947e91aa16b597081b000d4c97be47073ba5d2a8/github_copilot_sdk-1.0.35-py3-none-any.whl" =
          "a13f2f791e8531e298d7e2b3e04d0232a10b45c9cd4036bcd83c3d69fd94f29a";
        "7a/f0/f735cbd6be62225e1ad0672eb96840dee2513dbe3ade2b69d69050abf0de/google_auth-2.63.7-py3-none-any.whl" =
          "f16b9bebc3ce358cbc1196d2ce052c8aad0742a0ab869ec07f85de586abb6058";
        "10/cc/fda763ad38307bf6863fcb561fddadd77fce35d33c64936c8b2fb6943339/google_genai-3.11.1-py3-none-any.whl" =
          "00a4c01909a578d57c6dfabfde38dc38f485b3bb20881a4b5c5adc7b88d65f54";
        "05/6d/78dc67a9e779e594b49bf62604034d3a6aa428a55afc729cafda4b7333e1/googleapis_common_protos-1.76.0-py3-none-any.whl" =
          "59e13344a9f3651aa201a03e2bee815a3bf43a4baf1f9ff8a9b62a840ce25fac";
        "7a/34/259b28ea7a2a0c904b11cd36c79b8cef8019b26ee5dbe24e73b469dea347/greenlet-3.3.2-cp313-cp313-manylinux_2_24_x86_64.manylinux_2_28_x86_64.whl" =
          "b6997d360a4e6a4e936c0f9625b1c20416b8a0ea18a8e19cabbefc712e7397ab";
        "de/02/1156d5f5307f573b901b14373848b84e69ca6cab09169b8cc97d16a181f9/griffelib-2.4.1-py3-none-any.whl" =
          "76bc562f936ad1ce198d2cf6d0731bd5c92a7d934b69ef828ef22ee0ffdb62ce";
        "04/4b/29cac41a4d98d144bf5f6d33995617b185d14b22401f75ca86f384e87ff1/h11-0.16.0-py3-none-any.whl" =
          "63cf8bbe7522de3bf65932fda1d9c2772064ffb3dae62d55932da54b31cb6c86";
        "7e/22/e85faf23bd72a92d1921e37d674ca56eb298a3c8be31fdecef0ff2b3aaac/h2-4.4.1-py3-none-any.whl" =
          "0e25f1462b23c9cb82d9eb02e28bc706dac2a68cb457c6a0d74d63c8a2a5d0e6";
        "5c/10/512cf2d89ed1c9bd559ad6d7c44ef79f956d0ef44cb3817977244c201332/hf_xet-1.8.2-cp38-abi3-manylinux2014_x86_64.manylinux_2_17_x86_64.whl" =
          "37ca99065226ae1795d51108603d3b7822e2f95b6e643aa10a10ab59d0704802";
        "fd/ff/4733cda3db0a10ac9909ad1502c0d74e4b522bb964574f1bf178f43d0437/hindsight_api_slim-1.3.2-py3-none-any.whl" =
          "5f719f10528e5d6250848d852721cd2f87692c8e72e5562ad5b1b07b7f12625f";
        "71/b4/4a9fcfb2aef6ba44d9073ecd301443aa00b3dac95de5619f2a7de7ec8a91/hpack-4.2.0-py3-none-any.whl" =
          "858ac0b02280fa582b5080d68db0899c62a80375e0e5413a74970c5e518b6986";
        "7e/f5/f66802a942d491edb555dd61e3a9961140fd64c90bce1eafd741609d334d/httpcore-1.0.9-py3-none-any.whl" =
          "2d400746a40668fc9dec9810239072b40b4484b640a8c38fd654a024c7a1bf55";
        "3a/99/f09b0debe5548a1c72bda118309d664b281d463670d7afc54094e21784ab/httpcore2-2.18.1-py3-none-any.whl" =
          "7efa2a2bb6ee1c499859276252e65083b7ac434f9781a96c9a6d7178b9eec252";
        "79/f6/0caa51b077492a7306bdbd9dfb907a2246985f0aed1fe2d086255921848b/httptools-0.9.0-cp313-cp313-manylinux1_x86_64.manylinux_2_28_x86_64.manylinux_2_5_x86_64.whl" =
          "088de1738e1af624466a01c35d652dbe6fb825be887c76d68aa850621d81db88";
        "82/c6/dddba524648da23345e446e6413530474e19e44122dba752d34ae7c4ae57/httpx-0.29.0-py3-none-any.whl" =
          "6734dcf742ced6e8018e45d3f9f7728975b6b3e1085a24f3e2c056069d858bd1";
        "d2/fd/6668e5aec43ab844de6fc74927e155a3b37bf40d7c3790e49fc0406b6578/httpx_sse-0.4.3-py3-none-any.whl" =
          "0ac1c9fe3c0afad2e0ebb25a934a59f4c7823b60792691f779fad2c5568830fc";
        "ec/bc/be583006efe6a5bd50d64d3bbbea90d2bd42a5541868eda4d13359e17d18/httpx2-2.18.1-py3-none-any.whl" =
          "72412b3d2491b60287ed0d261b197e3b1b884212a2054925cc486a8f3d878372";
        "3f/46/7eaf352186f0255785a32016ea418f1f8a835b660a91c2cf14af70474ed5/huggingface_hub-2.8.0-py3-none-any.whl" =
          "e70940e7dda7b2c49d5bfe521d380501322ba9b96c33745318ffd902793c5ad6";
        "48/30/47d0bf6072f7252e6521f3447ccfa40b421b6824517f82854703d0f5a98b/hyperframe-6.1.0-py3-none-any.whl" =
          "b03380493a519fce58ea5af42e4a42317bf9bd425596f7a0835ffce80f1a42e5";
        "30/a7/caf58945e4b58d65a2e1600a58874c054186ed409c4ea39de423a0862dcb/idna-3.22-py3-none-any.whl" =
          "31a31af1332d71003834bba75d6ace36b5c68932a27e803d745d3fb0e78988e4";
        "7d/f9/97f2ca8bb3ec6e4b1d64f983ebe98b9a192faddff67fac3d6303a537e670/importlib_metadata-8.9.0-py3-none-any.whl" =
          "e0f761b6ea91ced3b0844c14c9d955224d538105921f8e6754c00f6ca79fba7f";
        "7f/66/b15ce62552d84bbfcec9a4873ab79d993a1dd4edb922cbfccae192bd5b5f/jaraco.classes-3.4.0-py3-none-any.whl" =
          "f662826b6bed8cace05e7ff873ce0f9283b5c924470fe664fff1c2f00f581790";
        "f2/58/bc8954bda5fcda97bd7c19be11b85f91973d67a706ed4a3aec33e7de22db/jaraco_context-6.1.2-py3-none-any.whl" =
          "bf8150b79a2d5d91ae48629d8b427a8f7ba0e1097dd6202a9059f29a36379535";
        "02/36/ecc85bc96c273dc8a11273ed4782272975e6338d4a3e9228621175edf0e3/jaraco_functools-4.6.0-py3-none-any.whl" =
          "99e3dc0060c5cbe8fcd1cdb36258e2a65ca40f1566b2033b12abb1bb44dd3c30";
        "b2/a3/e137168c9c44d18eff0376253da9f1e9234d0239e0ee230d2fee6cea8e55/jeepney-0.9.0-py3-none-any.whl" =
          "97e5714520c16fc0a45695e5365a2e11b81ea79bba796e26f9f1d178cb182683";
        "62/a1/3d680cbfd5f4b8f15abc1d571870c5fc3e594bb582bc3b64ea099db13e56/jinja2-3.1.6-py3-none-any.whl" =
          "85ece4451f492d0c13c5dd7c13a64681a86afae63a5f347908daf103ce6d2f67";
        "e9/62/dd16e09a80bffcbb069a6f22ef9df857f8b29dcfc658f52ecc4d856bdb73/jiter-0.21.0-cp313-cp313-manylinux2014_x86_64.manylinux_2_17_x86_64.whl" =
          "509aab1b15f117ea350d908ed1c04d8907cb1a54e46a5668f0a03cc7aeec5570";
        "14/2f/967ba146e6d58cf6a652da73885f52fc68001525b4197effc174321d70b4/jmespath-1.1.0-py3-none-any.whl" =
          "a5663118de4908c91729bea0acadca56526eb2698e83de10cd116ae0f4e97c64";
        "5e/7e/7ffaae13415e8f51c8e8d5d1845f2de7a27ebf2717e97a38d7e7446d6030/joserfc-1.8.0-py3-none-any.whl" =
          "176b836ac7ed9a46a88629e24076314b475f33a75d0bad7f26146e572eed7c79";
        "6e/11/8cc9e39ff1c5766904ae793a054690831bab32ca314bc0da6fd325e92893/json_repair-0.64.10-py3-none-any.whl" =
          "4e2bc466cae5f6846b539d6c582f1346a6328f0a4894a7a05942a56bde10a4ea";
        "0c/ec/e1db9922bceb168197a558a2b8c03a7963f1afe93517ddd3cf99f202f996/jsonref-1.1.0-py3-none-any.whl" =
          "590dc7773df6c21cbf948b5dac07a72a251db28b0238ceecce0a2abfa8ec30a9";
        "69/90/f63fb5873511e014207a475e2bb4e8b2e570d655b00ac19a9a0ca0a385ee/jsonschema-4.26.0-py3-none-any.whl" =
          "d489f15263b8d200f8387e64b4c3a75f06629559fb73deb8fdfb525f2dab50ce";
        "04/2c/9e69d73c4297508be9e3b64a970ea3971b3eb8db64ffc5802d40bd25981f/jsonschema_path-0.5.0-py3-none-any.whl" =
          "2790a070bc7abb08ea3dbe4d340ece4efadf639223001f020c7503229ba068e2";
        "41/45/1a4ed80516f02155c51f51e8cedb3c1902296743db0bbc66608a0db2814f/jsonschema_specifications-2025.9.1-py3-none-any.whl" =
          "98802fee3a11ee76ecaca44429fda8a41bff98b00a0f2838151b113f210cc6fe";
        "2e/1d/e8f7356d56e47bd9ed68392527ad3e48002b2fad808df4fd876b1c7f0f4b/kernels-0.19.3-cp313-cp313-manylinux2014_x86_64.manylinux_2_17_x86_64.whl" =
          "032a4ccde094dc1e53d585ab8bc3eb28f26aab1e9f4c975451c1ce0d8a502d94";
        "81/db/e655086b7f3a705df045bf0933bdd9c2f79bb3c97bfef1384598bb79a217/keyring-25.7.0-py3-none-any.whl" =
          "be4a0b195f149690c166e850609a477c532ddbfbaed96a404d4e43f8d5e2689f";
        "9c/e9/434f55bacf08519ddd1ad51cb9314913d7daeca454de69e5246874659440/litellm-1.114.0-cp310-abi3-manylinux_2_28_x86_64.whl" =
          "28bbf109aa9e9c0a09cb132ef40e5a11e102c915cb23ff60eb8325aa8c844be2";
        "88/41/0d91bfe45f8a2c6895a2e9e62d9f90b33191d43d1a68b2bdae310e662d58/lxml-6.2.1-cp313-cp313-manylinux_2_26_x86_64.manylinux_2_28_x86_64.whl" =
          "81307344fdc473cb0755f9162dde016dee27eb33de29066b87c35a2c4b6cc169";
        "d6/78/4f341c974130a464f08813d54113ed9e63d5e9c963fbe398300838922a67/magika-1.0.3-py3-none-manylinux_2_28_x86_64.whl" =
          "3e9b49134e8116ee40b431664dcbed9e199413efddcce1a173c734b4e0521529";
        "6d/a0/053d6af3e8f871e0073b4a36732d9e65be77a72e5434c31b94f6af78a6bb/mako-1.4.3-py3-none-any.whl" =
          "723296007c870bfd6b3f0c3230dba7198096e5269297ebf5e4eff9e7ffa39d4f";
        "0c/05/f387510bca370a9f1063ba63f63ac86e14b16234193b87674e1c2066e371/mammoth-1.13.1-py2.py3-none-any.whl" =
          "adfcdd5c9a47117f00738ad1bedeba4f6500c0088b02b06d41380a5c8c8b4a91";
        "18/9e/fe8e0e95757f448e97099819bdfcd0efeea28b85abb4944c13fa9165fe16/markdown_it_py-4.4.0-py3-none-any.whl" =
          "54aabf22be5c222fb6267aa11bed4c616658c7cee1ba0dc9bd87a1e3258395ad";
        "df/37/9905803c2df99e10c69df1b0ecaad16a559d51cec20e2929006975d1bedc/markdownify-1.2.4-py3-none-any.whl" =
          "e0375484fdd2bb007e86779fe34c59673d0011b14f8299953aaf0bf092269220";
        "ef/53/0e0c4f23f99cc0562858e1f66616c56f2e17ed0b77868418d05fa9ad6fce/markitdown-0.1.10-py3-none-any.whl" =
          "06972598b8181beac613fb4187625516f88f9c541a62db667a53f0b7edba7a1d";
        "63/e0/cec6865dfe88cb48fedd4b20aed6af5158e41092adcbf3e028bcc6ec2108/markupsafe-3.0.4-cp313-cp313-manylinux2014_x86_64.manylinux_2_17_x86_64.manylinux_2_28_x86_64.whl" =
          "434139499bb20b502ed3baa1f169e618f924a97e7a777fea1a49446d80106cf6";
        "f5/f4/e58bc33317c92a0203664daaf00bf6f41166cc0149e5d6870a03f7cd004a/mcp-1.30.0-py3-none-any.whl" =
          "666edb5009503e1047c9d60346a756f94b261f05cc2625f23d41c728ffc484d0";
        "b3/38/89ba8ad64ae25be8de66a6d463314cf1eb366222074cfda9ee839c56a4b4/mdurl-0.1.2-py3-none-any.whl" =
          "84008a41e51615a49fc9966191ff91509e3c40b939176e643fd50a5c2196b8f8";
        "5d/57/3c4b1c6f2e0cc29ba023802458ea3d2a996f87085559e4a5f2192d549532/more_itertools-11.2.1-py3-none-any.whl" =
          "35a7377edd1dd6608dcb2cdf534ded55ea32d49448875ad042cd3f879fb1ded0";
        "4e/b5/c7c8f1182b096a2bfef55b22a19e7917f3fddb2d4fec6d21bd11d0b7a367/multidict-7.3.0-cp313-cp313-manylinux2014_x86_64.manylinux_2_17_x86_64.manylinux_2_28_x86_64.whl" =
          "8dd1cdfeab333501abb99657744ef072a8be51dc19f6bd9589f934343d997d03";
        "40/d6/68dd5a83914bbcaf32b3165993f7955979916708cb0156d1e28231e18803/numpy-2.5.5-cp313-cp313-manylinux_2_27_x86_64.manylinux_2_28_x86_64.whl" =
          "824025655df929268bfe6b47ed91a00d14209a6f760847cf150be446829e1ce4";
        "9f/de/dc6eb84ef8d1f96af626c83b3da436b1a4d6b89aa52b560d4451f9ca8ef8/obstore-0.12.1-cp311-abi3-manylinux_2_17_x86_64.manylinux2014_x86_64.whl" =
          "d31b255aec88d37636d374a651f5efc684c89716ab64dea6ac89d75801933af2";
        "92/74/1f7c51522822e93aa91f633ebcd75688e2deebeca5901b2e6da8a8c5ad7c/onnxruntime-1.32.0-cp313-cp313-manylinux_2_28_x86_64.whl" =
          "02ea12a28c069ea8510093d95a7f6ff8126bfd9fc5c0d3381c03b80fb2b424ba";
        "86/08/fa9dfffadb0dcbf5441dccf48127976c0f683c77dd721fc25c1fefe4de25/openai-3.72.0-py3-none-any.whl" =
          "81a0b6989d73d526a3ea44db9cb2567655c84d137f94019e4eafdc2361790c1b";
        "31/57/9d3eb823a03c33e9d4c810e6a3276e3a6dc820a7fdc0961db2c04e613817/openapi_pydantic-0.6.0-py3-none-any.whl" =
          "8bd6d548a250da37db96f461bcd52b3468e8834ad7d6db14b00a6b2ebbd163a3";
        "c0/da/977ded879c29cbd04de313843e76868e6e13408a94ed6b987245dc7c8506/openpyxl-3.1.5-py2.py3-none-any.whl" =
          "5282c12b107bffeef825f4617dc029afaf41d0ea60823bbb665ef3079dc79de2";
        "df/7a/5fb1f2575720f2eede57a24fa0b30a44b12e38d3ca1ca1268a4df2b6475b/opentelemetry_api-1.46.2-py3-none-any.whl" =
          "fabde235081afc2c5a5203d5df75e15297720295c423a6258ac729b60d6ac15e";
        "f3/d4/32dc545f8c6d6271adbd4664ddbb397e17eae70a28fae5a27e768ee26a82/opentelemetry_exporter_http_transport-0.67b2-py3-none-any.whl" =
          "028d48b43a204239f703361310256562f93632de60123f11c349c65376b74f99";
        "d5/d5/b7cd91cac2a063d6d649f149a2d78d0aa9b38afc1af1f2e81ca12346cf59/opentelemetry_exporter_otlp_common-0.67b2-py3-none-any.whl" =
          "8be5c186b010caef4bc3713f8736d4c46cd08f9c9d2f0c9501a2776c65dfbde8";
        "94/8b/f73e710d7240e99d8b983a7dc911cbacd614b94aecd344f67f13c605c398/opentelemetry_exporter_otlp_proto_common-1.46.2-py3-none-any.whl" =
          "7015dd787cf1bd9ae1fe6f3b4069162f080ecb3e13b487357d1fad8e6e3d552d";
        "a4/a7/83c2c21df190b4b543d47f3cfa70e33692632a6c08aa225f1f4d13c942a9/opentelemetry_exporter_otlp_proto_http-1.46.2-py3-none-any.whl" =
          "3a1d6fe871a6977a0a1cef5c2d55015b6e3cea62b0ef8e761bd55ed25a999b13";
        "6b/e1/15ab18890d5a497a97f7a41c62622b530f26fe39fda00d44211151148329/opentelemetry_exporter_prometheus-0.67b2-py3-none-any.whl" =
          "9c5b0e220ee5ac9d76c8fe9da1628fe0a9f47211bc1b52b923f9497c2aade7e7";
        "1c/62/ac4c72132b5b2b1e53ec51bc7bcdf5eb54684c73e73f4de011e69ffd13b1/opentelemetry_instrumentation-0.67b2-py3-none-any.whl" =
          "f4662fc4766db45abb49317c165540718f841610ce05fcdd96e5d0e91f68a656";
        "4a/63/9beb1f50ba2ada736504eb7e09f36d09a5c7b83ade4e4c05b77c21fe8068/opentelemetry_instrumentation_asgi-0.67b2-py3-none-any.whl" =
          "0621762c34254f4f9ee3b8164f1574c9324d8abc8f1b2e7afd60c8de4e1815c0";
        "6f/8e/2f2b5a9875fb3c704beb33308239b97f4568b366805a4560869e3317488e/opentelemetry_instrumentation_fastapi-0.67b2-py3-none-any.whl" =
          "973808b93bd5847f334b151b1af5d7776a77fdf3576c8bb98261320075a253ba";
        "35/f2/07656f29a3b5a5b2377dc7bf2782c8b234313610473055897fac0b57571a/opentelemetry_proto-1.46.2-py3-none-any.whl" =
          "541730434c7e286b36add8f6cb9ec999e5ba9d005486e2542d5abe6cab540872";
        "d6/c7/68a49e841ce753490b6ce27f3d7ff4d7826cbf720bc41207d5e6c6f097c9/opentelemetry_sdk-1.46.2-py3-none-any.whl" =
          "97eb8db96090b74ef5532ffff5fa3af44ab2ff1bdf5406dca74940b499860af6";
        "2b/49/509e73f2c0836283e7b10257b5d1bc700e932b0ed6cf260db4586509bc1d/opentelemetry_semantic_conventions-0.67b2-py3-none-any.whl" =
          "aae493a3c8c5947a905bc4ed4983b2a38d149f312e5cf43098bb697abcb3d8c5";
        "8a/c1/b6e0fa6b531c99a0d04eb4eb919d6813648d0cdf804c96ef888e5399febc/opentelemetry_util_http-0.67b2-py3-none-any.whl" =
          "6e8eee93e6fd6a3a2c1ee5bbc8d09393071d96aa394b31170483c39b4bbd0563";
        "45/46/f8d83189ff5b7b2ff225a58c5908618cc4e86afe09e65d17a30ac68c9da4/orjson-3.13.0-cp313-cp313-manylinux_2_17_x86_64.manylinux2014_x86_64.whl" =
          "cbed5f4c4b88d94bcc36115f4c3bb3aa25da1563a5c3328aa3acebce2b083040";
        "ba/7b/5504f91c9c2733f693d7759e50ede5d27119d4da7e5836c46d3b5ff81d56/packaging-26.4-py3-none-any.whl" =
          "81383611a09c1bc0b08b76e0fd5829d7c6824c65b27a6aee339da133f4233ea2";
        "74/7e/2bfa9e23353796bd3a2bae1056916de6bcf03eeef7f1dde9d01964d36f22/pandas-3.1.2-cp313-cp313-manylinux_2_24_x86_64.manylinux_2_28_x86_64.whl" =
          "8b019b0f4875226840cd5ccaed037214f3498f11a28429b62e0d484686ca194f";
        "a2/e8/6d75ffd9784bce2e93d1ae4415649427e39a53bb172d4672b2b59c6f0a7b/pathable-0.6.0-py3-none-any.whl" =
          "82c4ca6c98c502ad12e0d4e9779b6210afee93c38990988c8c5d1b49bdcdf566";
        "20/8b/28c4eaec9d6b036a52cb44720408f26b1a143ca9bce76cc19e8f5de00ab4/pdfminer_six-20260107-py3-none-any.whl" =
          "366585ba97e80dffa8f00cebe303d2f381884d8637af4ce422f1df3ef38111a9";
        "25/27/0b40cb094fe566445fef76ff5c458b63031baf17c246b40b116d472ce2ac/pdfplumber-0.11.11-py3-none-any.whl" =
          "81fd7c493ac69a0645a68da49320e4e2cace05d99824439accc7b5b3d955f3bc";
        "a2/8d/a9c2a531da0ebb54b4a7174450e8534a39db112a141ae3a437de28420111/pgvector-0.5.1-py3-none-any.whl" =
          "ec5bcd5ffaefe6ecb2dcc9564ca921d284564b969183bc837a144604773af8ea";
        "ef/fe/f5cdaa2d1c4086e757430f368c271a58ee29cfe7378e7ae7b9d964015c25/pillow-13.0.0-cp313-cp313-manylinux_2_27_x86_64.manylinux_2_28_x86_64.whl" =
          "5f56499c1a74d2b862beb0c33b8016f99d095858455df9d21583bbbc1c15b582";
        "f3/6a/0fa5bfa0587d7d9285b6d07bfbd1b27bd73cfd934119bd58998e77550c4d/platformdirs-4.16.0-py3-none-any.whl" =
          "b1e850499b77dd0c1d949a34c72f54efa964c59e66eb94bcc9ea05ceeb33dc18";
        "05/34/796475cef46aab6d8090366a4a1518d3c4c4c468eeb1623c080198499603/prometheus_client-0.27.0-py3-none-any.whl" =
          "1698cdc725dec6256cc9e7080217907ac8dd6cc7fa580eefd11af72c9db10b78";
        "ed/74/08e6c1faf26ee2732023a3828787ba535557122774f4a386b1f715cbd8e0/propcache-0.5.4-cp313-cp313-manylinux2014_x86_64.manylinux_2_17_x86_64.manylinux_2_28_x86_64.whl" =
          "f85915e00dcb1cd9f2f890ead064ed40a27df06f0db65be427b29482ae357572";
        "ab/dd/0bc7e56284e996545738a7b59fd96c41ace162f6f542aa6a9ddf6e55f670/protobuf-7.37.0-cp310-abi3-manylinux2014_x86_64.whl" =
          "b711b8fea9ed92527a2239b1fc22b6f70a05ef1d58ff602d4698e35f10b271c7";
        "56/5c/87daea77c4132114d1a5da3a4928dd59446c3b3cc73d288cae08cf0b91a6/psycopg2_binary-2.9.13-cp313-cp313-manylinux2014_x86_64.manylinux_2_17_x86_64.whl" =
          "f04ada42bcd537adbaf8b7f3140237a204e452a88d0c1831cfce69f7d2e59f4e";
        "9a/46/12871550fb0613d149144bb9d41f22680d5f46717bc45a76eb5798c20c3f/py_key_value_aio-0.4.6-py3-none-any.whl" =
          "820b30c7959fc738ea3d00160cdb10cd258f51e38737b2add530defeea1ded77";
        "19/1f/3eefd5c84c35cae44549ce1c7f7e58f7945b34f5a6bce07a135438522073/pyasn1-0.6.5-py3-none-any.whl" =
          "4017b0fce125096b8573b39c989fdb1a4b19cf761e683398184550fea0e66587";
        "47/8d/d529b5d697919ba8c11ad626e835d4039be708a35b0d22de83a269a6682c/pyasn1_modules-0.4.2-py3-none-any.whl" =
          "29253a9207ce32b64c3ac6600edc75368f98473906e8fd1043bd6b5b1de2c14a";
        "b6/ae/315bbeee126a769cbde43cf4908acb4b40408d8bf8bbf334dd7368d8dadf/pycparser-3.12-py3-none-any.whl" =
          "a076f3f489b39b43ed13563a1dafe42447445bec2e294154ec5c57fcdda4c85e";
        "8a/8c/824a686c4ba815ddb0722f9e66272088bccd4e1ae1d2f7015375e4a4fc7f/pydantic-2.14.4-py3-none-any.whl" =
          "653a2ad9f6d8858529c77c72717d0ea991d6c6837fe683246b2f4b2bbfc3fadc";
        "17/c1/3226e6d7f5a4f736f38ac11a6fbb262d701889802595cdb0f53a885ac2e0/pydantic_extra_types-2.11.1-py3-none-any.whl" =
          "1722ea2bddae5628ace25f2aa685b69978ef533123e5638cfbddb999e0100ec1";
        "d3/35/b4540541f66c9bd9508e44e1147af2032a43bed1f279a696c22dfa4e0e4e/pydantic_settings-2.16.4-py3-none-any.whl" =
          "4847e7bee4579e8cc3c74beb22e462807270811e6aaadb4d07271a481e9daa75";
        "13/c2/62015187d0e986dafc530ea4df390fce3d3379c744959148806668d40ab9/pydantic_core-2.50.5-cp313-cp313-manylinux2014_x86_64.manylinux_2_17_x86_64.whl" =
          "cbfde3ad127786f1dea1a6cd89a5eb824a16203f24743ad2b4e07506f43bc844";
        "71/46/17f022dd3e953bf20a04a028a21ec746d942f8d2af30fa0f124fa0e6a684/pygments-2.21.0-py3-none-any.whl" =
          "2363c69b61c4a97c838da3b130dcd6468f4848992b21a82f2a63ec34377137d9";
        "50/ca/44de4e75f8aadc457f0634be3b542815078ded46dca30efb960edeecad6e/pyjwt-2.15.1-py3-none-any.whl" =
          "42d59d631f7768a1028a64c7ff581a9bf7519804daf91fc5b6c56e30eec5e193";
        "c8/e5/2e668bc1bc6fe22f9006694b5571a2dd2c9b874d6a21d16ee839c8f7f6ea/pypdfium2-5.15.2-py3-none-manylinux_2_17_x86_64.manylinux2014_x86_64.whl" =
          "dc31aea5b0fb9fefc9b537a65f4113980b2c40798445736a7e6565bc85161e37";
        "df/80/fc9d01d5ed37ba4c42ca2b55b4339ae6e200b456be3a1aaddf4a9fa99b8c/pyperclip-1.11.0-py3-none-any.whl" =
          "299403e9ff44581cb9ba2ffeed69c7aa96a008622ad0c46cb575ca75b5b84273";
        "2f/a9/52b89563d154433d79b51ed1eb4842bf7334cb2696891a7fe135618853d7/python_dateutil-4.0.0-py3-none-any.whl" =
          "a5e246f79eb80475e691bf93862cead98decd8a498cf53ba0516fcdc0f50dc1c";
        "60/d1/38f3a3405989a89ac18390803e70c6ad7c7760da4f9b83cbeca0c44a0c72/python_dotenv-1.2.4-py3-none-any.whl" =
          "42269a8a5b3fd54ffa6f3d84b18abed50064717576b4ecf03dc4a55d8aa04fdc";
        "e3/a2/d2348b0d28c7aa56c453e2d0d2594f2e6e2628c255ea15b5ff36e4ba712f/python_multipart-0.0.36-py3-none-any.whl" =
          "e6d7a974551954caacf5ac128d33f7908a36c75e703eeb532a2a65184ed17e80";
        "d9/4f/00be2196329ebbff56ce564aa94efb0fbc828d00de250b1980de1a34ab49/python_pptx-1.0.2-py3-none-any.whl" =
          "160838e0b8565a8b1f67947675886e9fea18aa5e795db7ae531606d68e785cba";
        "b6/25/564f3fc5b70c1398d706c51f2b1470d0ea0b1b2f96fee67877b6f5bdf3b6/pytz-2026.6-py2.py3-none-any.whl" =
          "7fed3fee8fd6bd4a2b7b75a8d56021d0624127bf69bd5691f115db929ac570b3";
        "6d/02/123fb71a562339d0d384f474ebd0020cf4abb4520716ba5e68b52aa69a43/pyyaml-6.0.5-cp313-cp313-manylinux2014_x86_64.manylinux_2_17_x86_64.manylinux_2_28_x86_64.whl" =
          "7ff4001d34d9ff63ad938638843db68848258d6c7f5d3590b2fd95ace847002e";
        "2c/58/ca301544e1fa93ed4f80d724bf5b194f6e4b945841c5bfd555878eea9fcb/referencing-0.37.0-py3-none-any.whl" =
          "381329a9f99628c9069361716891d34ad94af76e461dcb0335825aecc7692231";
        "3c/65/b73be335bde18643a5f07f5e959c8f5573dfda48f8b247c676b4afc7edd5/regex-2026.12.10-cp313-cp313-manylinux2014_x86_64.manylinux_2_17_x86_64.manylinux_2_28_x86_64.whl" =
          "a8abbac4b1665dbdf20b8bce25e70aa75f4b2b9d6bb74b38e5a87811b12bb74a";
        "a0/f4/c67b0b3f1b9245e8d266f0f112c500d50e5b4e83cb6f3b71b6528104182a/requests-2.34.2-py3-none-any.whl" =
          "2a0d60c172f83ac6ab31e4554906c0f3b3588d37b5cb939b1c061f4907e278e0";
        "82/3b/64d4899d73f91ba49a8c18a8ff3f0ea8f1c1d75481760df8c68ef5235bf5/rich-15.0.0-py3-none-any.whl" =
          "33bd4ef74232fb73fe9279a257718407f169c09b78a87ad3d296f548e27de0bb";
        "d1/4e/716b42bf066e180c1235783b46f095a5d871d05dca7006d2295aac29c491/rich_rst-2.2.0-py3-none-any.whl" =
          "1ea1c43813dc4a8d86475fce27ffb74e0ada3d4656c9f8130ba2a59868055fe9";
        "79/fc/7c296a563a893b0a23a73923ce27965ae15f658dcb58c0bcdd463e1671a2/rich_toolkit-0.20.6-py3-none-any.whl" =
          "465453ba6f94f99401f59f79fb562827ba5f6b4d4759015d40019f5c67750262";
        "1d/19/769c0a832d0f0a8d368f09ef7dee4caf53d46f391de489532bf44e1eee1d/rignore-0.8.1-cp313-cp313-manylinux_2_17_x86_64.manylinux2014_x86_64.whl" =
          "2ca91c91a53135889945e77b286215ecd41c8f1090398db97ca3459c5a290eb6";
        "a0/36/76fab39973ee11e7f9f357c55138197bb01c86f6502cb76487e3b4f42db0/rpds_py-2026.9.1-cp313-cp313-manylinux_2_17_x86_64.manylinux2014_x86_64.whl" =
          "7868b85224291c6cb6759f9b5adb9745f486d226f62b16a614dd5a2a5ab2b35b";
        "8a/ed/8594f59638e7c96391c6faa86ed7ff69c08ee18cc384af3cfcb374b711ab/s3transfer-0.19.4-py3-none-any.whl" =
          "9c2dbe1969cf080cbe1da01a99e96875c790dd4c98cfcc87b6f78a88b7b1d34b";
        "28/50/f203ff3a3ddfe19308efc83c5a3a29ed02bf786732ec35e68bf9162f3365/safetensors-0.8.0-cp310-abi3-manylinux_2_17_x86_64.manylinux2014_x86_64.whl" =
          "fd6f3f93c9a0a7cc2788ee63fb763353d4bd2e89b0751bc78fcf7dda00bea774";
        "b7/46/f5af3402b579fd5e11573ce652019a67074317e18c1935cc0b4ba9b35552/secretstorage-3.5.0-py3-none-any.whl" =
          "0ce65888c0725fcb2c5bc0fdb8e5438eece02c523557ea40ce0703c266248137";
        "73/e0/613112f430dbb739b3e467ce4211092402f7dcd46f2c656ef2bbcdf136cb/sentry_sdk-3.1.0-py3-none-any.whl" =
          "9fb72ef170a4f59c82e7f4ff01232beefc0160c1cd0eca713c4dac4e0d2a0687";
        "e0/f9/0595336914c5619e5f28a1fb793285925a8cd4b432c9da0a987836c7f822/shellingham-1.5.4-py2.py3-none-any.whl" =
          "7ecfff8f2fd72616f7481040475a65b2bf8af90a56c89140852d1120324e8686";
        "e9/44/75a9c9421471a6c4805dbf2356f7c181a29c1879239abab1ea2cc8f38b40/sniffio-1.3.1-py3-none-any.whl" =
          "2f6da418d1f1e0fddd844478f41680e794e6051915791a034ff65e5f100525a2";
        "c5/3b/91a60d8304276888a5f4cbf0430de9d8fe68e5ac15e0721f858d368c4011/soupsieve-4.1.5-py3-none-any.whl" =
          "dc826c879da19a5f4bac5bc326dbf02972eaae9fb63da33737ffa176112e073e";
        "e8/3a/db9ebc72f53d978fe0fdc77f2fb63a9ee76578b6622c39b11722b395e8fa/sqlalchemy-2.0.59-cp313-cp313-manylinux2014_x86_64.manylinux_2_17_x86_64.manylinux_2_28_x86_64.whl" =
          "2575064cf25c0860d9a49cb29bc732f465c696782014a892f5778c5cca2d9dc4";
        "35/a0/be6debe162562af0b4cfbe5eaf75b153bd506d10bb7027ee5f559718b5aa/sse_starlette-4.0.1-py3-none-any.whl" =
          "6541e721b83e15231fff916d9880249e60a857076ef4366e0006b379584074c5";
        "88/2e/947cfe02def9371c07cd5bf5b6b61c829e9aecb9904db02a66cfafbc1eec/starlette-1.10.0-py3-none-any.whl" =
          "478c0ab3b4ced6e82719849c118fa406f0278a3499c1a898cd15cd31bdc38ce4";
        "d7/c1/eb8f9debc45d3b7918a32ab756658a0904732f75e555402972246b0b8e71/tenacity-9.1.4-py3-none-any.whl" =
          "6095a360c919085f28c6527de529e76a06ad89b23659fa881ae0649b867a9d55";
        "37/e2/1f61f8c98f31418eb8ba62b2ef35d866caa82e5a7954843a0a4f17e0cb41/text2date-0.1.3-py3-none-any.whl" =
          "c6059b6847c58483a75a9a0212a20a81656b592262dc5cb039f1c80ab881d4b7";
        "54/1b/831f2de4840a25db1dd7b1afea433ccafe6bb10aca07e13264f2079462d0/threadpoolctl-3.8.0-py3-none-any.whl" =
          "f1b49c82704d50f13ffae019c727b0fa4f6791a58f48f06a09c45face1be66da";
        "37/62/cae690d9783146b0f81f564ada0f8f611de68178c0c9c7e1e969f0516b48/tiktoken-0.14.0-cp313-cp313-manylinux_2_28_x86_64.whl" =
          "26e60f6a956ee171ab728b37b8439905d7ea1db435c30f9822f291e9861c861d";
        "3a/40/6706b82693715581457c6d5423eaa7faae576bb0526c5738a57085eb4449/tokenizers-0.23.3-cp310-abi3-manylinux_2_17_x86_64.manylinux2014_x86_64.whl" =
          "376851d22bcf9d650a5c3090bb83e6cf9e895fbf0595369fa4cd43c1f69b5f87";
        "02/cd/4f8f648ae8bbaaecb068bb046857841cbf30f27efcc8cac895868e480637/toktok_rs-0.5.0-cp311-abi3-manylinux2014_x86_64.manylinux_2_17_x86_64.whl" =
          "2f62ddd0669d94ae04c5e40e8baf21209cd46fb639098e624f2e3e9543b66d40";
        "c3/49/6b0a22e69c844c0b18cb66c206bdd791693d0cf845badc5f84e6448f2192/tomlkit-0.15.3-py3-none-any.whl" =
          "a83ce6de3b648e68dd9b50aabadad749ba823eb58b1d026f3c0a283c4767a9c1";
        "62/3b/1be88874b4a3ba59026e1eb28bf3a1e9b56641162e86cbfd38baeb3282d9/tqdm-4.70.2-py3-none-any.whl" =
          "5420da0446299e28e4ffacbf567e78f76c304202c830ce2d8333284137ec592e";
        "07/b3/ddfec4c96dec0665e71b5d3df9137959e934888d392fa491532b90e8ba12/transformers-5.27.1-py3-none-any.whl" =
          "fa82934c056b7cbec8f5db14b2a9ed6ea80ca9e61594f35e434ce208ed5f3ca8";
        "51/e9/3a7820be2bb0fe53b6bc9c3be26d3d1158004e4c3ab953aa6840b955b1e9/truststore-0.10.5-py3-none-any.whl" =
          "9aaaedaefaf06d8b206278cf8b5012bc897f485a874503501e12d776df78951c";
        "a9/07/02fb328b19ad9994ab8cbfa34b99d8e3620c545bdafe6176a123bdc3998b/typer-0.29.4-py3-none-any.whl" =
          "263ada9e3ccb6a12d5d40daaf0d1e7410d8fc34d1db6866fe75b3aecccb5e2de";
        "95/35/77ed86be430bd179d34905d62cdb5ba6747c635737092088fcf03c753c61/types_requests-2.33.0.20261030-py3-none-any.whl" =
          "06cfc2e92399bf46eda78a65cd0e2203d29ebbeede78b4ab0a5922f749ce1492";
        "de/0c/ea2544850a7c135e15033a5c7a8e7211136184b7ae63e2239d557c2b3019/typing_inspection-0.4.5-py3-none-any.whl" =
          "bc210535442b39e1bf2805e0c7a17dfd6a4ace760c84c7f7d16245d23a6b1c39";
        "49/d3/b8441a820a491ddfc024b0b0cf0393375b75ea13866d9c66727e54c2fc80/typing_extensions-4.16.0-py3-none-any.whl" =
          "481caa481374e813c1b176ada14e97f1f67a4539ce9cfeb3f350d78d6370c2e8";
        "0a/66/9a06c2227fedfd4919f0eaaa8b94377d9730882a7e4f95823c9a331ab5e1/tzdata-2026.6-py2.py3-none-any.whl" =
          "0a10eec6e13ef16b627fabed9a5f2ba61a62b1c67f327305f4e7e412a70b4aec";
        "7b/c1/9be4e1a8a30db8729a86628073910e56f85aaf8a659e053f376a2e6ea5a8/tzlocal-5.4.5-py3-none-any.whl" =
          "ecab534f6d65d9deb4c4ea52c121ab6dd5958e9b878e71dcb102578269752454";
        "87/72/12d38c126874d030323bb747946348e0d6252ddc3155ee8c82ae9b61fc57/uncalled_for-0.7.0-py3-none-any.whl" =
          "9fd20178d7b485c753b2ea72387e10c23256feefd852ac7e6474d53bd01d718d";
        "2a/6c/4df62db7d535c9b55abf7dfc92f86f15234eb82f7f45ce9ffc2be9f70743/urllib3-2.8.1-py3-none-any.whl" =
          "12e17a1ecf5a4b92c85b50e43c624b039033bf0ffadb98f77cd8e53fa57b0435";
        "0c/91/6f86d2781c752382f77f9b7f1dbbbaafd5172e9cc7b36a9804f99a0d9007/uvicorn-0.58.0-py3-none-any.whl" =
          "438461e63406d4d7688c70cfe5b83ac9bbb3dae0554e653fe4d154c64665603e";
        "29/7b/24a67730c481018d24d1f741f7a2ee70dd1558ee0fef68ba1fe07011cc29/uvloop-0.24.0-cp313-cp313-manylinux2014_x86_64.manylinux_2_17_x86_64.manylinux_2_28_x86_64.whl" =
          "11ae276915df093f3d8981ced45b2f0922bee52803cb67afe1e5e021b8007727";
        "8a/cf/e3ad894ed5909a7c44b0707e89bc25d19a3d78b3a7aec846119443b6ae56/watchfiles-1.3.0-cp310-abi3-manylinux_2_17_x86_64.manylinux2014_x86_64.whl" =
          "b5768b49e426fd5b550b012c866db347cdf15c398ef98dc557b6e6b72fa74cd1";
        "ef/75/6a95f93661bba2f1a4ec82eb26c6d30e6ba253569ecabb7a675139db6051/websockets-17.4-cp313-cp313-manylinux1_x86_64.manylinux_2_28_x86_64.manylinux_2_5_x86_64.whl" =
          "25eb661d8ba7e2b85ebb4e7a1bb9f6a3280910ed10b84330a7abfb5ed32d2764";
        "c2/1e/770d73e0cc82a41602cb2cb184769c28bdbaa9b998944d577a1097c18da3/wrapt-2.5.2-cp313-cp313-manylinux1_x86_64.manylinux_2_28_x86_64.manylinux_2_5_x86_64.whl" =
          "8b039b3a296762db1908d6108365225393c4fb33c1dbc5f00aa36f8302eaeaa0";
        "a4/f5/10b68b7b1544245097b2a1b8238f66f2fc6dcaeb24ba5d917f52bd2eed4f/wsproto-1.3.2-py3-none-any.whl" =
          "61eea322cdf56e8cc904bd3ad7573359a242ba65688716b0710a5eb12beab584";
        "1a/62/c8d562e7766786ba6587d09c5a8ba9f718ed3fa8af7f4553e8f91c36f302/xlrd-2.0.2-py2.py3-none-any.whl" =
          "ea762c3d29f4cca48d82df517b6d89fbce4db3107f9d78713e48cd321d5c9aa9";
        "37/50/eb5f73b3291f1ef6a66b670e2f2dc3f091e419585ba3c0be7520c9ee50fc/xlsxwriter-3.3.6-py3-none-any.whl" =
          "685797489e0a88470efa96c433ff463e0991edd136ca85f99811f549947efe0b";
        "0e/b7/a82a49bf88340b837ef6972b508a1604ae377b9e6904b46b10cf5f1cf925/yarl-1.25.1-cp313-cp313-manylinux2014_x86_64.manylinux_2_17_x86_64.manylinux_2_28_x86_64.whl" =
          "be80550d9bfe83d9b62398a37081a90434e6df2d978ec345c3d2820de6beddab";
        "b8/44/7bd2007260da11cccca29ba2d4c345f1287aa663db38ee7cefeabf6386a5/zipp-4.1.2-py3-none-any.whl" =
          "b30cb6cd253122169c47de245ca24a86bac2a5d3802ba15bf7ba6414eb9e144d";
      };
  files =
    lib.mapAttrsToList
      (
        name: sha256:
        fetchurl {
          url = "https://huggingface.co/intfloat/multilingual-e5-small/resolve/614241f622f53c4eeff9890bdc4f31cfecc418b3/onnx/${name}";
          inherit name sha256;
        }
      )
      {
        "model.onnx" = "ca456c06b3a9505ddfd9131408916dd79290368331e7d76bb621f1cba6bc8665";
        "tokenizer.json" = "0b44a9d7b51c3c62626640cda0e2c2f70fdacdc25bbbd68038369d14ebdf4c39";
        "config.json" = "bbb7c1333fc4b3e27fbc9cd5d2070aabcc1d4dfb99917c3633e772f97545a6b6";
        "special_tokens_map.json" = "d05497f1da52c5e09554c0cd874037a083e1dc1b9cfd48034d1c717f1afc07a7";
        "tokenizer_config.json" = "a1d6bc8734a6f635dc158508bef000f8e2e5a759c7d92f984b2c86e5ff53425b";
      };
in
python313.pkgs.buildPythonApplication {
  pname = "hindsight-api";
  version = "1.3.2";
  src = fetchurl {
    url = "https://files.pythonhosted.org/packages/8b/7e/878cd22118fa09b28ee9482f681380665e49a4c8a9329d504b45296f631e/hindsight_api-1.3.2.tar.gz";
    sha256 = "b14c8d5d265a0673c4cc625e0cab4c894668fcc7d1e4b6eff716adbaa7f74078";
  };
  pyproject = true;
  build-system = [ python313.pkgs.setuptools ];
  nativeBuildInputs = [
    autoPatchelfHook
    python313.pkgs.pip
  ];
  buildInputs = [
    stdenv.cc.cc.lib
    zlib
    openssl
  ];
  postPatch = ''
    substituteInPlace pyproject.toml --replace-fail 'hindsight-api-slim[all]' 'hindsight-api-slim[local-onnx]'
  '';
  preBuild = ''
    mkdir wheels
    for wheel in ${lib.escapeShellArgs wheels}; do
      ln -s "$wheel" "wheels/''${wheel#*-}"
    done
    python -m pip install --ignore-installed --no-index --find-links=wheels --prefix="$out" --no-compile 'hindsight-api-slim[local-onnx]==1.3.2'
    # The meta package installs the same entry points as the slim wheel.
    rm -r "$out/bin"
    export PYTHONPATH="$out/${python313.sitePackages}:$PYTHONPATH"
  '';
  passthru.model = runCommand "hindsight-onnx" { } ''
    mkdir "$out"
    ${lib.concatMapStringsSep "\n" (file: "ln -s ${file} $out/${file.name}") files}
  '';
  # The text2date subprocess starts a fresh interpreter outside the wrapper.
  makeWrapperArgs = [
    "--prefix"
    "PYTHONPATH"
    ":"
    "${placeholder "out"}/${python313.sitePackages}"
  ];
  pythonImportsCheck = [
    "hindsight_api.main"
    "onnxruntime"
    "transformers"
  ];
  meta = {
    mainProgram = "hindsight-api";
    platforms = [ "x86_64-linux" ];
  };
}
