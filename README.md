# Allie Extensions Store

Ready-to-push GitHub repository for Allie Extensions (`DroppyKit` droplets).

## Contents
- `catalog.json` — Extension store index (22 extensions)
- `icons/` — Extension icons
- `releases/` — Built `.droplet.zip` bundles
- `build-all.sh` — Script to rebuild all 22 `.droplet.zip` bundles locally

## 1. Build All Bundles (if not already built)
```bash
bash build-all.sh
```

## 2. Replace `<YOUR_USER>/<YOUR_REPO>` in `catalog.json`
```bash
sed -i '' 's|<YOUR_USER>/<YOUR_REPO>|YOUR_GITHUB_USERNAME/Allie-Extensions|g' catalog.json
```

## 3. Push to GitHub
```bash
git init
git add .
git commit -m "Publish Allie Extensions store"
git branch -M main
git remote add origin https://github.com/YOUR_GITHUB_USERNAME/Allie-Extensions.git
git push -u origin main
```

## 4. Connect Allie
Open **Allie → Settings → Extensions → GitHub Marketplace**, set **Catalog URL** to:
```
https://raw.githubusercontent.com/YOUR_GITHUB_USERNAME/Allie-Extensions/main
```
Then click **Refresh Catalog**.
