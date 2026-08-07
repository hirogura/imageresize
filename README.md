# imageresize

指定した監視フォルダ内の画像（jpg / jpeg / png）を自動でリサイズし、出力フォルダへ保存する Python サービスです。

- Web UI の「保存して適用」ボタンを押した時点で初めて監視を開始します
- 既にリサイズ済みのファイルはスキップします（重複生成防止）
- 出力先フォルダは自由に指定可能（デフォルト: `/opt/lxd-data/images-resize`）

## 構成

```
├── app.py                    # アプリケーション本体（Flask + watchdog）
├── config.example.json       # 設定ファイルのテンプレート（Git 管理対象）
├── config.json               # 実行時設定（個人情報を含む可能性があるため Git 管理外 / .gitignore）
├── install-imageresize.sh    # インストール・アンインストールスクリプト
└── README.md
```

## インストール

### 方法 1: ワンライナー（GitHub から取得）

```bash
curl -sSL https://raw.githubusercontent.com/hirogura/imageresize/main/install-imageresize.sh | sudo bash
```

### 方法 2: スクリプトをダウンロードして実行

```bash
wget https://raw.githubusercontent.com/hirogura/imageresize/main/install-imageresize.sh
sudo bash install-imageresize.sh
```

### 方法 3: リポジトリをクローンして実行

```bash
git clone https://github.com/hirogura/imageresize.git
sudo bash imageresize/install-imageresize.sh
```

インストール処理は以下のことを行います。

1. GitHub からアプリケーション本体を `/opt/image-resize` に取得（既存リポジトリがあれば更新）
2. Python venv を作成し、依存パッケージ（Pillow / watchdog / flask）をインストール
3. `config.json` が存在しない場合は `config.example.json` から作成
4. systemd サービス `image-resize` を登録・起動

## 設定

### config.json

`/opt/image-resize/config.json` を編集します。

| キー | 説明 | デフォルト |
|---|---|---|
| `watch_folder` | 監視するフォルダ | `/opt/lxd-data/images` |
| `output_folder` | 出力先フォルダ（空欄で監視フォルダ内の `resize/` サブフォルダ） | `/opt/lxd-data/images-resize` |
| `resize_width` | リサイズ幅 (px) | `1024` |
| `resize_height` | リサイズ高さ (px) | `1024` |
| `keep_aspect_ratio` | アスペクト比を保持するか | `true` |
| `output_suffix` | 出力ファイル名のサフィックス（空欄で元ファイル名と同じ） | `""` |
| `extensions` | 対象の拡張子 | `[".jpg", ".jpeg", ".png"]` |
| `enabled` | 監視を有効にするか | `false` |
| `port` | Web UI のポート番号 | `3324` |

※ `config.json` はローカルのパス等を含むため `.gitignore` で除外されており、Git には push されません。

### Web UI

- ブラウザで `http://<ホスト>:3324` にアクセスします
- 設定画面から各項目を編集し、「保存して適用」を押すと監視が開始されます
- フォルダ内容の確認やテスト画像の追加も Web UI から行えます

## サービスの管理

```bash
sudo systemctl status image-resize
sudo systemctl restart image-resize
sudo journalctl -u image-resize -f
```

## アンインストール

```bash
sudo bash /opt/image-resize/install-imageresize.sh --uninstall
```

または手動で:

```bash
sudo systemctl stop image-resize
sudo systemctl disable image-resize
sudo rm /etc/systemd/system/image-resize.service
sudo systemctl daemon-reload
sudo rm -rf /opt/image-resize
```

※ 監視フォルダ / 出力フォルダ内の画像ファイルは削除されません。必要に応じて手動で削除してください。

## 開発

```bash
git clone https://github.com/hirogura/imageresize.git
cd imageresize
python3 -m venv venv
venv/bin/pip install Pillow watchdog flask
venv/bin/python app.py
```

## ライセンス

このプロジェクトは [MIT License](LICENSE) の下で公開されています。

変更を加える場合はローカルのブランチで開発し、GitHub の `main` ブランチへマージしてください。インストールスクリプトは `main` ブランチの内容を取得します。
