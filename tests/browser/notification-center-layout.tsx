import React from 'react'
import GameHeader from '../../src/components/layout/GameHeader'
export default function FixtureLayout({title,subtitle,children}){
 return <><GameHeader title={title} subtitle={subtitle}/><main style={{padding:16,maxWidth:1500,margin:'auto'}}>{children}</main></>
}
