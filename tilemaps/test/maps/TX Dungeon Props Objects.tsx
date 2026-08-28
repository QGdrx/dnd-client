<?xml version="1.0" encoding="UTF-8"?>
<tileset version="1.10" tiledversion="1.12.2" name="TX Dungeon Props Objects" tilewidth="160" tileheight="127" tilecount="5" columns="0">
 <grid orientation="orthogonal" width="1" height="1"/>
 <tile id="0">
  <image source="../../../textures/Worldbuilding/Donjon/Objects/Pillar.png" width="24" height="86"/>
 </tile>
 <tile id="1">
  <image source="../../../textures/Worldbuilding/Donjon/Objects/Pillar2.png" width="24" height="86"/>
 </tile>
 <tile id="2">
  <image source="../../../textures/Worldbuilding/Donjon/Objects/Statue.png" width="46" height="82"/>
 </tile>
 <tile id="3">
  <image source="../../../textures/Worldbuilding/Donjon/Objects/Statue2.png" width="46" height="82"/>
 </tile>
 <tile id="6">
  <properties>
   <property name="e" type="bool" value="true"/>
   <property name="interactable" type="bool" value="true"/>
  </properties>
  <image source="../../../textures/Worldbuilding/Donjon/door.png" width="160" height="127"/>
  <objectgroup draworder="index" id="2">
   <object id="1" x="0" y="0" width="160" height="127">
    <properties>
     <property name="end" type="bool" value="true"/>
     <property name="interactable" type="bool" value="true"/>
    </properties>
   </object>
  </objectgroup>
 </tile>
</tileset>
