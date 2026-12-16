# YUZU-98 · Ink Sepolia Testnet (live mode)

Testnet only. No real funds. The live web app is `app.html`; its default mode is still the Simulator. Use the **INK SEPOLIA (763373)** toggle in the top bar to go live.

Deployed 2026-12-15 with the animated on-chain renderer (`YuzuRenderer` + five `YuzuSvg*` libraries). `#0000` tokenURI is about 80 KB; its SVG is 22,231 bytes.

## Network settings

| Setting | Value |
|---|---|
| Network name | Ink Sepolia |
| Chain ID | 763373 (`0xba5ed`) |
| RPC | https://rpc-gel-sepolia.inkonchain.com |
| Explorer (Blockscout) | https://explorer-sepolia.inkonchain.com |
| Currency | ETH (Sepolia) |
| Test ETH faucet | https://inkonchain.com/faucet |
| Mock tokens + reward NFT | one click in the app: 05 Markets > Deposit tab > Grab free test tokens |

The header **Connect Wallet** button connects and adds or switches to Ink Sepolia in one flow.

## Core contracts

| Contract | Address |
|---|---|
| YuzuToken | [0xd9039117f1e8489718489DCdAC199008139A6Bf0](https://explorer-sepolia.inkonchain.com/address/0xd9039117f1e8489718489DCdAC199008139A6Bf0) |
| YuzuRegistry | [0xbAD25bDA2F3BfDc61a19740B9f8C67f3302becc8](https://explorer-sepolia.inkonchain.com/address/0xbAD25bDA2F3BfDc61a19740B9f8C67f3302becc8) |
| YuzuNavLens | [0x9F96A0D88D6E58683328023Bcc2B6f5F2151C9b8](https://explorer-sepolia.inkonchain.com/address/0x9F96A0D88D6E58683328023Bcc2B6f5F2151C9b8) |
| YuzuPriceArchive | [0x4b59a6C7953c4EC4da2eC0adF308CC521614BF04](https://explorer-sepolia.inkonchain.com/address/0x4b59a6C7953c4EC4da2eC0adF308CC521614BF04) |
| YuzuRelativeStrengthAdapter | [0x6f83fEe908f7cAF20dc0E926E593471cD06616d4](https://explorer-sepolia.inkonchain.com/address/0x6f83fEe908f7cAF20dc0E926E593471cD06616d4) |
| Yuzu98v2 | [0x0A8757d7F0A0861dae7b0e181edeea64D975154D](https://explorer-sepolia.inkonchain.com/address/0x0A8757d7F0A0861dae7b0e181edeea64D975154D) |
| YuzuSocketBay | [0xD82F657Fc54c8807b793b8A9e3A29BD765364132](https://explorer-sepolia.inkonchain.com/address/0xD82F657Fc54c8807b793b8A9e3A29BD765364132) |
| YuzuRenderer | [0x5ac03A2753d469c7035976bf51F382157D45E8cD](https://explorer-sepolia.inkonchain.com/address/0x5ac03A2753d469c7035976bf51F382157D45E8cD) |
| YuzuTreasury | [0x2A29501d358faEB6806163498c1B1E03BbBa0eF1](https://explorer-sepolia.inkonchain.com/address/0x2A29501d358faEB6806163498c1B1E03BbBa0eF1) |
| YuzuPoolHook | [0x93cDd0c7543d7120F07B95C6AB8D2eA085312880](https://explorer-sepolia.inkonchain.com/address/0x93cDd0c7543d7120F07B95C6AB8D2eA085312880) |
| YuzuDistributor | [0x676cc96DEC4969f462DCE3B2E16a20808818FBb8](https://explorer-sepolia.inkonchain.com/address/0x676cc96DEC4969f462DCE3B2E16a20808818FBb8) |
| YuzuCartridge | [0xCA202d58Fe44626d244203cCea8Bb563B4aE8C43](https://explorer-sepolia.inkonchain.com/address/0xCA202d58Fe44626d244203cCea8Bb563B4aE8C43) |
| YuzuAccountCompanion | [0x216998355059Fd0448eD5f1F091a308Be0D45766](https://explorer-sepolia.inkonchain.com/address/0x216998355059Fd0448eD5f1F091a308Be0D45766) |
| YuzuSeeder | [0x5548ea238435a75562b91be84ab2F2cC04114Bf6](https://explorer-sepolia.inkonchain.com/address/0x5548ea238435a75562b91be84ab2F2cC04114Bf6) |

## SVG libraries (linked into YuzuRenderer)

| Library | Address |
|---|---|
| YuzuSvgBayLib | [0xaaEF437E94997985aA9Efd484C7e748c0A7f2031](https://explorer-sepolia.inkonchain.com/address/0xaaEF437E94997985aA9Efd484C7e748c0A7f2031) |
| YuzuSvgChassisLib | [0x5B2F9c2c451AB15fe597121937e1d9F903b74D9f](https://explorer-sepolia.inkonchain.com/address/0x5B2F9c2c451AB15fe597121937e1d9F903b74D9f) |
| YuzuSvgCrateLib | [0xa76C5Fb0b5e649c1B82262a1F2EE8656aF8D5d44](https://explorer-sepolia.inkonchain.com/address/0xa76C5Fb0b5e649c1B82262a1F2EE8656aF8D5d44) |
| YuzuSvgDeckLib | [0x538CB3067Fa57580C985b076BFf7AB59efE337c1](https://explorer-sepolia.inkonchain.com/address/0x538CB3067Fa57580C985b076BFf7AB59efE337c1) |
| YuzuSvgScreenLib | [0x0514FFbC7e2F42f4Ef86cA6eBDa49a88A8B1B30a](https://explorer-sepolia.inkonchain.com/address/0x0514FFbC7e2F42f4Ef86cA6eBDa49a88A8B1B30a) |

YuzuSvgPaletteLib is inlined and was not deployed separately.

## Vaults (ERC-6551, 50 pre-deployed; #0000 is the founder unit)

- #0000 [0x12d2F786A74131e11Aa0E4B20D324b1b2673E345](https://explorer-sepolia.inkonchain.com/address/0x12d2F786A74131e11Aa0E4B20D324b1b2673E345)
- #0001 [0xcD261213ba73bEfD83279fdd6bBC81C19Ef6dCDF](https://explorer-sepolia.inkonchain.com/address/0xcD261213ba73bEfD83279fdd6bBC81C19Ef6dCDF)
- #0002 [0x241ce1d640D64141C8340eB0167B6A39e482b294](https://explorer-sepolia.inkonchain.com/address/0x241ce1d640D64141C8340eB0167B6A39e482b294)
- #0003 [0x1A8722c90Be41892aEC5b4c11F553f9645CAEf74](https://explorer-sepolia.inkonchain.com/address/0x1A8722c90Be41892aEC5b4c11F553f9645CAEf74)
- #0004 [0x786B80e6c2edf2038A75e011c99876b1Fc9DE6Dc](https://explorer-sepolia.inkonchain.com/address/0x786B80e6c2edf2038A75e011c99876b1Fc9DE6Dc)
- #0005 [0x6C7518849754DAE09d32A979178eA15F975E9855](https://explorer-sepolia.inkonchain.com/address/0x6C7518849754DAE09d32A979178eA15F975E9855)
- #0006 [0xFd0D9cDfe8c9C49767e932e78BF00B80Ecc7ff19](https://explorer-sepolia.inkonchain.com/address/0xFd0D9cDfe8c9C49767e932e78BF00B80Ecc7ff19)
- #0007 [0x38b0697DEf363d896BF4a836612F091b930Acbdc](https://explorer-sepolia.inkonchain.com/address/0x38b0697DEf363d896BF4a836612F091b930Acbdc)
- #0008 [0x7708D499897Dd07FB4cD87CE003e2860b87E88E3](https://explorer-sepolia.inkonchain.com/address/0x7708D499897Dd07FB4cD87CE003e2860b87E88E3)
- #0009 [0x54c72945A990a4885107d27c5f81B49FA161FBE9](https://explorer-sepolia.inkonchain.com/address/0x54c72945A990a4885107d27c5f81B49FA161FBE9)
- #0010 [0x017CA197ea985577793C1e177786aF3056FE01E1](https://explorer-sepolia.inkonchain.com/address/0x017CA197ea985577793C1e177786aF3056FE01E1)
- #0011 [0x112FF013A149821790Bb6D45F51ed1cB71Cb30AC](https://explorer-sepolia.inkonchain.com/address/0x112FF013A149821790Bb6D45F51ed1cB71Cb30AC)
- #0012 [0x77Ac2B9c673E6091c2E99a6503Ea5E911f16A142](https://explorer-sepolia.inkonchain.com/address/0x77Ac2B9c673E6091c2E99a6503Ea5E911f16A142)
- #0013 [0x6C5b80Ca58E45447B89FFB81F05B9B39605d2506](https://explorer-sepolia.inkonchain.com/address/0x6C5b80Ca58E45447B89FFB81F05B9B39605d2506)
- #0014 [0x3cC899F0dd3645D0BDaE353A2Ad805Bc3e27A220](https://explorer-sepolia.inkonchain.com/address/0x3cC899F0dd3645D0BDaE353A2Ad805Bc3e27A220)
- #0015 [0x0732a9B9213645848F7D544478844Ba8ee5DeB12](https://explorer-sepolia.inkonchain.com/address/0x0732a9B9213645848F7D544478844Ba8ee5DeB12)
- #0016 [0xE164F1a5F49232acd04C7E5Cd62FdC34E781F6A7](https://explorer-sepolia.inkonchain.com/address/0xE164F1a5F49232acd04C7E5Cd62FdC34E781F6A7)
- #0017 [0x4080eCAD675DA747afEf64c8214630A2412a725f](https://explorer-sepolia.inkonchain.com/address/0x4080eCAD675DA747afEf64c8214630A2412a725f)
- #0018 [0x192e77523887f8AE1D81Fa6A7A9d7d6A2315B602](https://explorer-sepolia.inkonchain.com/address/0x192e77523887f8AE1D81Fa6A7A9d7d6A2315B602)
- #0019 [0xb448249681C3a6B4586684EDCFD2B20A5F636535](https://explorer-sepolia.inkonchain.com/address/0xb448249681C3a6B4586684EDCFD2B20A5F636535)
- #0020 [0x0e3AbBB0328758e965c61FA5817e4191C522C14c](https://explorer-sepolia.inkonchain.com/address/0x0e3AbBB0328758e965c61FA5817e4191C522C14c)
- #0021 [0x368583159D12Df6d75E5C24A0b916389Ca925799](https://explorer-sepolia.inkonchain.com/address/0x368583159D12Df6d75E5C24A0b916389Ca925799)
- #0022 [0x0a82f882705e819E88710e82D7A26b8b6C9175E3](https://explorer-sepolia.inkonchain.com/address/0x0a82f882705e819E88710e82D7A26b8b6C9175E3)
- #0023 [0x0f058d7E65dED63C8bfEfcD6644d199BcE723D75](https://explorer-sepolia.inkonchain.com/address/0x0f058d7E65dED63C8bfEfcD6644d199BcE723D75)
- #0024 [0xE7480e94AC85c5da216C899090f81dC2655F231D](https://explorer-sepolia.inkonchain.com/address/0xE7480e94AC85c5da216C899090f81dC2655F231D)
- #0025 [0x4c393D85fE3D534B0ACb73F448FB44F969f28E5e](https://explorer-sepolia.inkonchain.com/address/0x4c393D85fE3D534B0ACb73F448FB44F969f28E5e)
- #0026 [0x74516Ff5e91f5F1771d5d39DacD5BAaE66a47538](https://explorer-sepolia.inkonchain.com/address/0x74516Ff5e91f5F1771d5d39DacD5BAaE66a47538)
- #0027 [0xbd898A19A5b947A40fB3425929Df0f353a283927](https://explorer-sepolia.inkonchain.com/address/0xbd898A19A5b947A40fB3425929Df0f353a283927)
- #0028 [0xD0Fa7A67546d0774E42b206a66d990658E62Bb5f](https://explorer-sepolia.inkonchain.com/address/0xD0Fa7A67546d0774E42b206a66d990658E62Bb5f)
- #0029 [0xbaCF259eAC64eA1BbdEA432e4599c5Aa74A9e2fa](https://explorer-sepolia.inkonchain.com/address/0xbaCF259eAC64eA1BbdEA432e4599c5Aa74A9e2fa)
- #0030 [0x237cA23357Db6b9615dc71960b8F49EA31E0c0c1](https://explorer-sepolia.inkonchain.com/address/0x237cA23357Db6b9615dc71960b8F49EA31E0c0c1)
- #0031 [0x246AF0bdd349E3e2D98962fa8C70D8436bC793F0](https://explorer-sepolia.inkonchain.com/address/0x246AF0bdd349E3e2D98962fa8C70D8436bC793F0)
- #0032 [0xDEc96fAA57763E69F5C07D69182694524C4fA654](https://explorer-sepolia.inkonchain.com/address/0xDEc96fAA57763E69F5C07D69182694524C4fA654)
- #0033 [0xb063D9fEEC0F157754384cbb67D4bc5A26c37A28](https://explorer-sepolia.inkonchain.com/address/0xb063D9fEEC0F157754384cbb67D4bc5A26c37A28)
- #0034 [0x7c19Dc4a894e67945Ae32F5c467b416D9ab3308b](https://explorer-sepolia.inkonchain.com/address/0x7c19Dc4a894e67945Ae32F5c467b416D9ab3308b)
- #0035 [0x93C96F1B7541C1068ccC717d9df29d2aaA3210a2](https://explorer-sepolia.inkonchain.com/address/0x93C96F1B7541C1068ccC717d9df29d2aaA3210a2)
- #0036 [0x43A8E008941f8Ce1893210Ff08d38f15bB590A0E](https://explorer-sepolia.inkonchain.com/address/0x43A8E008941f8Ce1893210Ff08d38f15bB590A0E)
- #0037 [0xbEe0F4aFB5541408bEFdadcd4bfb2996dcfBef1D](https://explorer-sepolia.inkonchain.com/address/0xbEe0F4aFB5541408bEFdadcd4bfb2996dcfBef1D)
- #0038 [0x2F450e327c6A5B466Cfa270D3c35C6DffBa621e9](https://explorer-sepolia.inkonchain.com/address/0x2F450e327c6A5B466Cfa270D3c35C6DffBa621e9)
- #0039 [0x9F444D13DfcA16E56Df98CB59d3ac68Ad96F6bCf](https://explorer-sepolia.inkonchain.com/address/0x9F444D13DfcA16E56Df98CB59d3ac68Ad96F6bCf)
- #0040 [0x5941dac2d6225b4c428397eE94FF408ff26A7Ce4](https://explorer-sepolia.inkonchain.com/address/0x5941dac2d6225b4c428397eE94FF408ff26A7Ce4)
- #0041 [0xED9B98d5a38CeAEFB48F5C28FFC74fFfE7Af9d81](https://explorer-sepolia.inkonchain.com/address/0xED9B98d5a38CeAEFB48F5C28FFC74fFfE7Af9d81)
- #0042 [0xa4f6AcdA2Bb4b94529e0BF46bC324d74Bb24AC9a](https://explorer-sepolia.inkonchain.com/address/0xa4f6AcdA2Bb4b94529e0BF46bC324d74Bb24AC9a)
- #0043 [0x370A75C1fC9C15B67C222633072fCa730E949744](https://explorer-sepolia.inkonchain.com/address/0x370A75C1fC9C15B67C222633072fCa730E949744)
- #0044 [0x2091960d91867F9934C22b5b2152a48E0195324C](https://explorer-sepolia.inkonchain.com/address/0x2091960d91867F9934C22b5b2152a48E0195324C)
- #0045 [0x62A06fdc0749D8a8D3b3853df7F11f0740D1c3D7](https://explorer-sepolia.inkonchain.com/address/0x62A06fdc0749D8a8D3b3853df7F11f0740D1c3D7)
- #0046 [0xBc38D04210D2e99457bc5b21ffBF1d7976b8dEE7](https://explorer-sepolia.inkonchain.com/address/0xBc38D04210D2e99457bc5b21ffBF1d7976b8dEE7)
- #0047 [0x2c454e1B44a336673272dE4CA009ffe1940E3A6F](https://explorer-sepolia.inkonchain.com/address/0x2c454e1B44a336673272dE4CA009ffe1940E3A6F)
- #0048 [0x855972daCb844aB7b98ddD2b0eEeF60eBc0d40eE](https://explorer-sepolia.inkonchain.com/address/0x855972daCb844aB7b98ddD2b0eEeF60eBc0d40eE)
- #0049 [0xE5b598FbD46e9f3FF35632F9d0BDb43513033737](https://explorer-sepolia.inkonchain.com/address/0xE5b598FbD46e9f3FF35632F9d0BDb43513033737)

## Mocks and helpers

| Contract | Address |
|---|---|
| SepoliaFaucetHelper | [0x1e7a3884Cd1F10eBB4FD781e51AeD0005d95c29b](https://explorer-sepolia.inkonchain.com/address/0x1e7a3884Cd1F10eBB4FD781e51AeD0005d95c29b) |
| SepoliaMockRouter (every registry route) | [0x3c3c1970DBE6c07e3A7cC2Af0F70E6fc28d1Ce38](https://explorer-sepolia.inkonchain.com/address/0x3c3c1970DBE6c07e3A7cC2Af0F70E6fc28d1Ce38) |
| SepoliaRewardNFT (mock reward NFT) | [0xC7c74e848BDf9b5CaCdE4474f2FdB3ccd2C8219f](https://explorer-sepolia.inkonchain.com/address/0xC7c74e848BDf9b5CaCdE4474f2FdB3ccd2C8219f) |
| SepoliaRewardDripper (claim relay target, selector `claimRewards()`) | [0x69279829b53bfF5D46C64d8Eb04b66F25AcA5988](https://explorer-sepolia.inkonchain.com/address/0x69279829b53bfF5D46C64d8Eb04b66F25AcA5988) |
| MockV4PoolManager | [0xaA49c3426eeBac6dE8d06E406ec3db32a20163c0](https://explorer-sepolia.inkonchain.com/address/0xaA49c3426eeBac6dE8d06E406ec3db32a20163c0) |
| MockPyth | [0xE18Af44Ca4201b7cf9dE42a9541a4A778600724b](https://explorer-sepolia.inkonchain.com/address/0xE18Af44Ca4201b7cf9dE42a9541a4A778600724b) |
| WETH | [0x4200000000000000000000000000000000000006](https://explorer-sepolia.inkonchain.com/address/0x4200000000000000000000000000000000000006) |
| Mock USDC | [0x509Fe54Ee35034DE80b4c78758573615d1ae1119](https://explorer-sepolia.inkonchain.com/address/0x509Fe54Ee35034DE80b4c78758573615d1ae1119) |
| Mock USDG | [0xB55d2009BA84f8f379394e0729016858B0D9f22F](https://explorer-sepolia.inkonchain.com/address/0xB55d2009BA84f8f379394e0729016858B0D9f22F) |
| Mock kBTC | [0xC72538f86d8Ae7239CCe2d1336c207d0a858288C](https://explorer-sepolia.inkonchain.com/address/0xC72538f86d8Ae7239CCe2d1336c207d0a858288C) |
| Mock wSPYx | [0x073012EbDE2C9F688A09114d8461953aed1C73c1](https://explorer-sepolia.inkonchain.com/address/0x073012EbDE2C9F688A09114d8461953aed1C73c1) |
| Mock wNVDAx | [0x0bbf6410567bbfff580001c75cA8EE8697689907](https://explorer-sepolia.inkonchain.com/address/0x0bbf6410567bbfff580001c75cA8EE8697689907) |
| Mock wAAPLx | [0x7940e455d219e7E6C4C099ef5fdeCd4AA204f05e](https://explorer-sepolia.inkonchain.com/address/0x7940e455d219e7E6C4C099ef5fdeCd4AA204f05e) |
| Mock wTSLAx | [0x7a4ED769141DA77250a6771a997932aD4D40ee77](https://explorer-sepolia.inkonchain.com/address/0x7a4ED769141DA77250a6771a997932aD4D40ee77) |
| Mock wSPCXx | [0x413a4d8d8755603ea0767762ed08F6F0C2Aa9A68](https://explorer-sepolia.inkonchain.com/address/0x413a4d8d8755603ea0767762ed08F6F0C2Aa9A68) |
| Mock wPLTRx | [0xD2aF3e4fC0fEBA4495248E341a2015f901c90DE1](https://explorer-sepolia.inkonchain.com/address/0xD2aF3e4fC0fEBA4495248E341a2015f901c90DE1) |

## Mock price feeds

| Feed | Address |
|---|---|
| Feed ETH/USD | [0xc478a39931e7714ee8E5081dB8e5ad7afe7076a9](https://explorer-sepolia.inkonchain.com/address/0xc478a39931e7714ee8E5081dB8e5ad7afe7076a9) |
| Feed BTC/USD | [0x546456749113239fDE1E63f5e472d4cd4Ff746dF](https://explorer-sepolia.inkonchain.com/address/0x546456749113239fDE1E63f5e472d4cd4Ff746dF) |
| Feed USDG/USD | [0xe3D5Af533f13eaA54730d240b8c39D110501d897](https://explorer-sepolia.inkonchain.com/address/0xe3D5Af533f13eaA54730d240b8c39D110501d897) |
| Feed wSPYx | [0x62eE11c19932af408227a3f4804cab86384733e3](https://explorer-sepolia.inkonchain.com/address/0x62eE11c19932af408227a3f4804cab86384733e3) |
| Feed wNVDAx | [0xda03b101d4FfB5371Dc2e09Dd9f9fc6234C0e329](https://explorer-sepolia.inkonchain.com/address/0xda03b101d4FfB5371Dc2e09Dd9f9fc6234C0e329) |
| Feed wAAPLx | [0x274D1d75617487Fb9044b4A28A14b47a4F945122](https://explorer-sepolia.inkonchain.com/address/0x274D1d75617487Fb9044b4A28A14b47a4F945122) |
| Feed wTSLAx | [0xED4192dA8A926Cf89b01be7B11eEd9888fA6bABf](https://explorer-sepolia.inkonchain.com/address/0xED4192dA8A926Cf89b01be7B11eEd9888fA6bABf) |
| Feed wSPCXx | [0x244634c88695A7cd0c697132064E867Aa8928155](https://explorer-sepolia.inkonchain.com/address/0x244634c88695A7cd0c697132064E867Aa8928155) |
| Feed wPLTRx | [0xE62C86406ded9ae8BdCbaBF68ca8B6F8D3fa9caf](https://explorer-sepolia.inkonchain.com/address/0xE62C86406ded9ae8BdCbaBF68ca8B6F8D3fa9caf) |

## Claim Relay timelock

The 48-hour registry timelock for the claim relay unlocks at **2026-12-17 02:24:42 UTC (2026-12-16 21:24:42 EST)**. Op hash `0xced43d47b677c45136691fb39e4d542c77b9c4d736f306dad70a9f7fd240fa1e`. After that the deployer runs the registry execute step, then **Claim via relay** works.

## After the next redeploy

Every deployed address lives in ONE object, `SEPOLIA_ADDRESSES`, in the `<script id="sepoliaAddresses">` block near the top of `app.html`. Replace its values and nothing else.

## 4-step quickstart (also shown as a bar in the app)

1. **Connect** your wallet (the header button and the bar share one connection).
2. **Switch to Ink Sepolia** (adds the network if needed).
3. **Grab Free Test Tokens** (mock USDC, USDG, kBTC, six wStocks and a reward NFT; get test ETH at the faucet first).
4. **Mint / Swap / Claim**.

## 5-minute burn-in checklist

1. Open `app.html` and press **INK SEPOLIA (763373)**. The amber banner reads INK SEPOLIA TESTNET · NO REAL FUNDS. The hero now shows live data: Liquid balance and the Vault link come from YuzuNavLens / YuzuAccount; the unit buttons list #0000 plus any unit you own.
2. Run steps 1 to 3 of the quickstart.
3. Press **Mint new terminal** (price is read from the Seeder, currently 0.150 ETH) and mint one crate. It shows up as a unit button.
4. Press that unit, then in Mint & Specs use **Commit + auto Reveal**. The page waits 2+ blocks, reveals, and re-renders the on-chain SVG.
5. **Deposit** a mock token into the vault, then run a small **Tier-1 swap** (about 1% of vault NAV; the mock router has price impact).
6. **Claim & compound** (hero or Holdings) claims any closed Distributor epochs for the selected unit. Before the first public mint (#0001) plus one week, it tells you there is nothing to claim.
7. Optional safety path: mint with your own Guardian address, then **boltForSale** or **decommissionAndRaidSeed** (EIP-712 co-sign).
8. **NFT Bay**: move the mock reward NFT into your vault, then press **Claim via relay**. The whitelist is behind a 48h registry timelock that **unlocks Dec 16, 2026 at 9:24 PM EST (Dec 17, 2026 02:24 UTC)**; the app says so until then.
9. Toggle back to **SIMULATOR**. Nothing in the simulator should have changed.

Every write button shows a pending state while the transaction confirms, and every transaction links to `explorer-sepolia.inkonchain.com/tx/...` in the log panel. Reverts are translated to plain language. `Reload ethers` only appears if the ethers CDN script fails to load.
