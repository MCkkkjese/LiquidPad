<img src="docs/icon.png" width="96" alt="LiquidPad 圖示">

# LiquidPad

**把手柄放到 Mac 螢幕上。** LiquidPad 是一個 macOS 虛擬手柄：用滑鼠、觸控或遠端桌面點按畫面上的按鈕，它就會替你送出鍵盤按鍵，或把手柄訊號傳給模擬器。

![LiquidPad 主視窗](docs/xbox.png)

## 這個專案做了什麼

手邊沒有實體手柄，或是從平板、手機遠端連回 Mac 時，鍵盤操作的遊戲很難玩。LiquidPad 在螢幕上提供一支完整的手柄，並處理了這幾件事：

- **把手柄變成鍵盤。** 每個按鈕和搖桿方向都對應一個鍵盤按鍵，按下就送出、放開就停止。
- **不搶走遊戲焦點。** 點手柄時，鍵盤焦點會留在遊戲上，視窗也可以保持在最上層。
- **把手柄訊號傳給模擬器。** 內建 DSU（Cemuhook）伺服器，支援這個協定的模擬器可以收到真正的類比搖桿數值，而不只是方向鍵。
- **為遠端操作設計。** 遠端點擊常常太短、游標也只有一個，所以加入了最短按住時間、點按鎖定，以及減少畫面變化的低流量模式。

## 功能

### 四種手柄外觀

| Xbox | Switch |
|---|---|
| ![Xbox](docs/xbox.png) | ![Switch](docs/switchPro.png) |
| **PlayStation** | **SNES** |
| ![PlayStation](docs/playstation.png) | ![SNES](docs/retro.png) |

按鈕上可以顯示手柄標示、對應的鍵盤按鍵，或兩者都顯示。

### 直接在手柄上改按鍵

按「編輯按鍵」，點手柄上的按鈕，再按鍵盤按鍵就完成了。也可以在設定頁一次檢視全部對應，或從清單挑選遠端無法直接送出的按鍵。

![編輯按鍵](docs/edit.png)

設定頁列出全部按鍵，點一下欄位再按鍵盤就能更換：

<img src="docs/settings-keys.png" width="480" alt="按鍵對應設定">

### 極簡顯示

按「極簡顯示」後只留下手柄本體，其他部分完全透明，點到透明處會直接操作後面的遊戲。拖曳手柄外殼可以移動位置；手柄下方的兩個小按鈕可回到完整視窗，或開啟選單調整大小與設定。

![極簡顯示](docs/minimal.png)

### 遠端使用

| 設定 | 作用 |
|---|---|
| 低流量畫面 | 關閉動畫與陰影，減少遠端桌面要傳送的畫面變化 |
| 最短按住時間 | 每次按下至少維持指定的毫秒數，避免遊戲漏掉太短的點擊 |
| 點按鎖定 | 點一下按住、再點一下放開，只有一個游標也能同時按多個按鈕 |

<img src="docs/settings-remote.png" width="480" alt="遠端使用設定">

### 背景執行

關閉視窗後會繼續執行，可從選單列的手柄圖示重新開啟。

### 自動檢查更新

開啟時和之後每天會向 GitHub 查詢一次最新版本。有新版本時，視窗下方會出現「更新到 x.x」，按一下就會下載、驗證、安裝並重新開啟。可以在「設定 → 關於」手動檢查，或關閉自動檢查。

![視窗下方的更新按鈕](docs/update.png)

<img src="docs/settings-about.png" width="480" alt="關於頁面">

更新後，系統會要求重新允許「輔助使用」權限。

## 安裝

需要 Apple 晶片的 Mac，以及 macOS 26 或更新版本。

1. 從 [Releases](https://github.com/MCkkkjese/LiquidPad/releases/latest) 下載 DMG，打開後把 LiquidPad 拖到「應用程式」。
2. App 沒有經過 Apple 公證，第一次開啟會被擋下。請到「系統設定 → 隱私權與安全性」按「強制打開」。
3. 在「隱私權與安全性 → 輔助使用」允許 LiquidPad，才能送出鍵盤輸入。

## 使用方式

- **鍵盤輸出：** 先點一下遊戲視窗，再按手柄。左下角會顯示目前輸出到哪個 App。
- **模擬器：** 在模擬器的 DSU／Cemuhook 設定中連線到 `127.0.0.1`，連接埠 `26760`。

## 自行編譯

使用 Swift 6、SwiftUI 與 AppKit，沒有第三方套件。需要安裝 Xcode。

```bash
./build_app.sh   # 產生 LiquidPad.app
./make_dmg.sh    # 產生 build/LiquidPad-<版本>.dmg
```

| 位置 | 內容 |
|---|---|
| `Sources/LiquidPad/Models` | 手柄外觀、按鍵對應與輸入狀態 |
| `Sources/LiquidPad/Engine` | 鍵盤事件輸出、DSU 伺服器與自動更新 |
| `Sources/LiquidPad/Views` | 手柄、編輯模式與設定介面 |

## 授權

以 [MIT 授權條款](LICENSE) 釋出，可以自由使用、修改與散布，只需保留著作權聲明。
