# bizidealcennetine
cd bizidealcennetine
# chrome da test için 
flutter run -d chrome --web-browser-flag "--disable-web-security"
# android için 
flutter build apk --release

flutter build appbundle --release

Android ve iOS mağazalarında görünen sürüm, `pubspec.yaml` dosyasındaki
`version` satırının `+` öncesindeki bölümüdür. Play Store sürümünü hazırlarken
`+` sonrasındaki Android derleme numarasını artırın. GitHub Actions, iOS derleme
numarası için iş akışı sayacını kullanır.

# github
git reset --hard HEAD~1
git push origin master --force
