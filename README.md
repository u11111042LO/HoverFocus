# HoverFocus

極簡的 macOS「焦點跟隨滑鼠」小工具。游標在視窗上停留約 0.15 秒後，該視窗會自動取得鍵盤焦點，但不會被拉到其他視窗前面。

例如大視窗 A 上方覆蓋著小視窗 B、C：滑到 A 的可見區域可以直接輸入，B、C 仍會留在 A 上方。

## 隱私與權限

- 不連接網路。
- 不讀寫你的文件。
- 不監聽或記錄鍵盤。
- 只讀取游標位置與螢幕上的視窗資訊。
- 使用 macOS 輔助使用 API 將目標視窗設為作用中。

## 系統相容性

macOS 沒有公開提供「聚焦但不提高視窗層級」的 API，因此本工具使用系統內建但未公開的 SkyLight 介面。它不會增加資料存取權限，但 macOS 大版本更新後可能需要重新調整程式。

所有程式邏輯都在 `Sources/main.swift`，可直接檢查。

## 專案結構

- `Sources/main.swift`：游標偵測、視窗辨識、焦點切換與選單列功能。
- `Info.plist`：App 名稱、識別碼與背景執行設定。
- `build.sh`：在本機編譯並簽署 `HoverFocus.app`。
- `build/`：本機編譯成品，不會提交到 GitHub。

## 建置與執行

打開「終端機」，執行：

```sh
cd ~/Desktop/HoverFocus
./build.sh
open build/HoverFocus.app
```

第一次執行會要求「輔助使用」權限。請在「系統設定 → 隱私權與安全性 → 輔助使用」允許 HoverFocus，然後重新開啟程式。

若重新建置後突然沒有反應，請在「輔助使用」設定中刪除舊的 HoverFocus 項目，再重新開啟 App 並允許一次。這是本機臨時簽章更新後，macOS 仍保留舊權限紀錄造成的。

執行後，選單列會顯示 `HF`。從選單可以暫停、重新啟用或結束。

## 修改反應時間

打開 `Sources/main.swift`，修改：

```swift
private let hoverDelay: TimeInterval = 0.15
```

修改後再執行一次 `./build.sh`。

## 移除

先從選單列結束 HoverFocus，再刪除整個 `HoverFocus` 資料夾，並到「輔助使用」設定移除 HoverFocus 權限即可。

## 授權與致謝

本專案採用 [GNU GPL v3 或更新版本](https://www.gnu.org/licenses/gpl-3.0.html)。「只聚焦但不提高視窗層級」的事件處理方式參考並改寫自 [sbmpost/AutoRaise](https://github.com/sbmpost/AutoRaise)，感謝原作者與貢獻者。
